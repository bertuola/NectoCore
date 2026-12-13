#!/usr/bin/env escript

-mode(compile).
-include_lib("kernel/include/file.hrl").

-define(REPOSITORY, "bertuola/OpenDSC").
-define(INTEROP_WORKFLOW, ".github/workflows/interop.yml").
-define(INTEROP_RUN_PREFIX, "https://github.com/bertuola/OpenDSC/actions/runs/").
-define(GENERATED_PATHS, [
    "generated/s6a_r19/",
    "generated/s13_r19/",
    "generated/cx_r19/",
    "generated/sh_r19/",
    "generated/slg_r19/",
    "generated/slh_r19/",
    "generated/doic_rfc8581/",
    "generated/.sh_inherited/",
    "generated/.slg_inherited/",
    "test/fixtures/backend/generated/",
    "test/fixtures/s6a/generated/",
    "test/fixtures/cx/generated/"
]).

main(["--fixture", Path]) ->
    fixture(Path);
main(Args) ->
    case parse_args(Args, #{}) of
        {ok, Options} -> run(Options);
        {error, _} -> usage()
    end.

usage() ->
    io:put_chars(standard_error, [
        "Usage:\n",
        "  gen_platform_baseline.escript --fixture <json>\n",
        "  gen_platform_baseline.escript --repo-root <path> --revision <sha>\n",
        "    --rebar-base-dir <fresh-path> --provisional --output <path>\n",
        "    --diagnostic <path> --interop-evidence <json>\n",
        "  gen_platform_baseline.escript --repo-root <path> --revision <sha>\n",
        "    --finalize <provisional-json> --output <path> --diagnostic <path>\n"
    ]),
    halt(2).

parse_args([], Options) ->
    {ok, Options};
parse_args(["--provisional" | Rest], Options) ->
    put_option(mode, provisional, Rest, Options);
parse_args(["--repo-root", Value | Rest], Options) ->
    put_option(repo_root, Value, Rest, Options);
parse_args(["--revision", Value | Rest], Options) ->
    put_option(revision, Value, Rest, Options);
parse_args(["--rebar-base-dir", Value | Rest], Options) ->
    put_option(rebar_base_dir, Value, Rest, Options);
parse_args(["--output", Value | Rest], Options) ->
    put_option(output, Value, Rest, Options);
parse_args(["--diagnostic", Value | Rest], Options) ->
    put_option(diagnostic, Value, Rest, Options);
parse_args(["--interop-evidence", Value | Rest], Options) ->
    put_option(interop_evidence, Value, Rest, Options);
parse_args(["--finalize", Value | Rest], Options) ->
    put_option(finalize, Value, Rest, Options);
parse_args(_, _) ->
    {error, invalid_arguments}.

put_option(Key, Value, Rest, Options) ->
    case maps:is_key(Key, Options) of
        true -> {error, duplicate_option};
        false -> parse_args(Rest, Options#{Key => Value})
    end.

run(Options) ->
    case normalize_options(Options) of
        {ok, Normalized} ->
            case maps:get(mode, Normalized) of
                provisional -> run_provisional(Normalized);
                finalize -> run_finalization(Normalized)
            end;
        {error, Reason, Diagnostic} ->
            write_failure_diagnostic(Diagnostic, undefined, Reason, empty_commands())
    end.

normalize_options(Options) ->
    Mode =
        case {maps:get(mode, Options, undefined), maps:is_key(finalize, Options)} of
            {provisional, false} -> provisional;
            {undefined, true} -> finalize;
            _ -> invalid
        end,
    Required =
        case Mode of
            provisional -> [repo_root, revision, rebar_base_dir, output, diagnostic, interop_evidence];
            finalize -> [repo_root, revision, output, diagnostic, finalize];
            invalid -> []
        end,
    case Mode =/= invalid andalso lists:all(fun(Key) -> maps:is_key(Key, Options) end, Required) of
        false ->
            {error, invalid_arguments, maps:get(diagnostic, Options, undefined)};
        true ->
            normalize_paths(Mode, Options)
    end.

normalize_paths(Mode, Options) ->
    Keys =
        case Mode of
            provisional -> [repo_root, rebar_base_dir, output, diagnostic, interop_evidence];
            finalize -> [repo_root, output, diagnostic, finalize]
        end,
    try
        Paths = lists:foldl(
            fun(Key, Acc) ->
                Value = maps:get(Key, Options),
                true = is_list(Value),
                true = filename:pathtype(Value) =:= absolute,
                Acc#{Key => filename:absname(Value)}
            end,
            Options#{mode => Mode},
            Keys
        ),
        case valid_revision(maps:get(revision, Options)) of
            true -> validate_path_separation(Paths);
            false -> {error, invalid_revision, maps:get(diagnostic, Paths)}
        end
    catch
        _:_ -> {error, paths_must_be_absolute, maps:get(diagnostic, Options, undefined)}
    end.

validate_path_separation(Paths) ->
    Root = maps:get(repo_root, Paths),
    Output = maps:get(output, Paths),
    Diagnostic = maps:get(diagnostic, Paths),
    case path_within(Output, Root) orelse path_within(Diagnostic, Root) orelse
        Output =:= Diagnostic of
        true -> {error, output_paths_must_be_distinct_and_outside_candidate, Diagnostic};
        false ->
            case maps:get(mode, Paths) of
                provisional ->
                    Evidence = maps:get(interop_evidence, Paths),
                    BuildDir = maps:get(rebar_base_dir, Paths),
                    BuildDirAllowed = BuildDir =:= filename:join(Root, "_build") orelse
                        not path_within(BuildDir, Root),
                    case not BuildDirAllowed orelse path_within(Evidence, Root) orelse
                        BuildDir =:= Output orelse
                        BuildDir =:= Diagnostic of
                        true ->
                            {error, invalid_build_or_evidence_path, Diagnostic};
                        false -> {ok, Paths}
                    end;
                finalize ->
                    Provisional = maps:get(finalize, Paths),
                    case path_within(Provisional, Root) orelse Provisional =:= Output orelse
                        Provisional =:= Diagnostic of
                        true -> {error, provisional_path_must_be_distinct_and_outside_candidate, Diagnostic};
                        false -> {ok, Paths}
                    end
            end
    end.

path_within(Path, Parent) ->
    PathParts = filename:split(filename:absname(Path)),
    ParentParts = filename:split(filename:absname(Parent)),
    lists:prefix(ParentParts, PathParts).

valid_revision(Revision) when is_list(Revision) ->
    re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match;
valid_revision(_) ->
    false.

run_provisional(Options) ->
    Root = maps:get(repo_root, Options),
    Revision = maps:get(revision, Options),
    Diagnostic = maps:get(diagnostic, Options),
    Commands0 = empty_commands(),
    case verify_candidate(Root, Revision, before) of
        ok ->
            case verify_release_versions(Root) of
                ok ->
                    case prepare_build_environment(maps:get(rebar_base_dir, Options)) of
                        {ok, BuildEnv} ->
                            case read_interop(maps:get(interop_evidence, Options), Revision) of
                                {ok, Interop} ->
                                    collect_baseline(Options, BuildEnv, Interop, Commands0);
                                {error, Reason} ->
                                    write_failure_diagnostic(
                                        Diagnostic, Revision, Reason, Commands0
                                    )
                            end;
                        {error, Reason} ->
                            write_failure_diagnostic(Diagnostic, Revision, Reason, Commands0)
                    end;
                {error, Reason} ->
                    write_failure_diagnostic(Diagnostic, Revision, Reason, Commands0)
            end;
        {error, Reason} ->
            write_failure_diagnostic(Diagnostic, Revision, Reason, Commands0)
    end.

collect_baseline(Options, BuildEnv, Interop, Commands0) ->
    Root = maps:get(repo_root, Options),
    Revision = maps:get(revision, Options),
    Diagnostic = maps:get(diagnostic, Options),
    {ok, Pins} = read_toolchain_pins(Root),
    case preflight_toolchain(Root, Pins, BuildEnv) of
        {ok, Toolchain} ->
            Commands1 = Commands0#{preflight => command_state(passed, 0)},
            case ct_directories(Root) of
                {ok, Directories} ->
                    Commands2 = run_test_commands(Root, BuildEnv, Commands1),
                    _ = cleanup_test_app_locks(Root),
                    Inventory = inventory_suites(Root, maps:get(rebar_base_dir, Options), Directories),
                    Coverage = analyze_coverage(Root, maps:get(rebar_base_dir, Options)),
                    case verify_candidate(Root, Revision, 'after') of
                        ok ->
                            case complete_evidence(Commands2, Inventory, Coverage) of
                                true ->
                                    Report = baseline_report(
                                        Revision, Toolchain, Commands2, Inventory, Coverage, Interop
                                    ),
                                    write_success_report(maps:get(output, Options), Report);
                                false ->
                                    write_failure_diagnostic(
                                        maps:get(diagnostic, Options),
                                        Revision,
                                        incomplete_reason(Commands2, Inventory, Coverage),
                                        Commands2
                                    )
                            end;
                        {error, Reason} ->
                            write_failure_diagnostic(
                                Diagnostic, Revision, Reason, Commands2
                            )
                    end;
                {error, Reason} ->
                    write_failure_diagnostic(Diagnostic, Revision, Reason, Commands1)
            end;
        {error, Reason} ->
            write_failure_diagnostic(
                Diagnostic, Revision, Reason, Commands0#{preflight => command_state(failed, null)}
            )
    end.

empty_commands() ->
    #{
        eunit => command_state(not_run, null),
        common_test => command_state(not_run, null),
        coverage => command_state(not_run, null),
        compile => command_state(not_run, null),
        preflight => command_state(not_run, null)
    }.

command_state(Outcome, ExitStatus) ->
    #{<<"outcome">> => atom_to_binary(Outcome, utf8), <<"exit_status">> => ExitStatus}.

run_test_commands(Root, BuildEnv, Commands) ->
    Rebar = maps:get(rebar3, BuildEnv),
    RunCompile = run_process(Rebar, ["compile"], Root, maps:get(environment, BuildEnv), false),
    Commands1 = Commands#{compile => process_state(RunCompile)},
    case process_state(RunCompile) of
        #{<<"outcome">> := <<"passed">>} ->
            run_profile_tests(Root, BuildEnv, Rebar, Commands1);
        _ ->
            Commands1
    end.

cleanup_test_app_locks(Root) ->
    Path = filename:join([Root, "test_apps", "opendsc_test_eir", "rebar.lock"]),
    _ = file:delete(Path),
    ok.

run_profile_tests(Root, BuildEnv, Rebar, Commands) ->
    RunEunit = run_process(
        Rebar, ["eunit", "--cover"], Root, maps:get(environment, BuildEnv), false
    ),
    Commands1 = Commands#{eunit => process_state(RunEunit)},
    RunCt = run_process(
        Rebar, ["ct", "--cover"], Root, maps:get(environment, BuildEnv), false
    ),
    Commands2 = Commands1#{common_test => process_state(RunCt)},
    RunCover = run_process(Rebar, ["cover"], Root, maps:get(environment, BuildEnv), false),
    Commands2#{coverage => process_state(RunCover)}.

process_state({ok, 0, _}) ->
    command_state(passed, 0);
process_state({ok, Status, _}) ->
    command_state(failed, Status);
process_state({error, _}) ->
    command_state(not_run, null).

prepare_build_environment(BuildDir0) ->
    BuildDir = filename:absname(BuildDir0),
    case ensure_empty_directory(BuildDir) of
        ok ->
            Home = BuildDir ++ "-home",
            Tmp = BuildDir ++ "-tmp",
            case {make_private_directory(Home), make_private_directory(Tmp)} of
                {ok, ok} ->
                    case {os:find_executable("escript"), os:find_executable("rebar3"),
                        os:find_executable("git")} of
                        {false, _, _} -> {error, missing_escript};
                        {_, false, _} -> {error, missing_rebar3};
                        {_, _, false} -> {error, missing_git};
                        {Es, Rebar, Git} ->
                            OriginalPath = os:getenv("PATH"),
                            Environment = [
                                {"PATH", OriginalPath},
                                {"HOME", Home},
                                {"TMPDIR", Tmp},
                                {"DBUS_SESSION_BUS_ADDRESS", os:getenv("DBUS_SESSION_BUS_ADDRESS")},
                                {"XDG_RUNTIME_DIR", os:getenv("XDG_RUNTIME_DIR")},
                                {"REBAR_BASE_DIR", BuildDir},
                                {"ERL_CRASH_DUMP", filename:join(Tmp, "erl_crash.dump")},
                                {"ERL_CRASH_DUMP_BYTES", "0"},
                                {"OPENDSC_RUN_NETNS", false}
                            ],
                            sanitize_environment(Environment),
                            {ok, #{
                                directory => BuildDir,
                                home => Home,
                                tmp => Tmp,
                                escript => filename:absname(Es),
                                rebar3 => filename:absname(Rebar),
                                git => filename:absname(Git),
                                environment => Environment
                            }}
                    end;
                {{error, _} = Error, _} -> Error;
                {_, {error, _} = Error} -> Error
            end;
        {error, _} = Error ->
            Error
    end.

ensure_empty_directory(Path) ->
    case file:read_file_info(Path) of
        {error, enoent} ->
            make_private_directory(Path);
        {ok, #file_info{type = directory}} ->
            case file:list_dir(Path) of
                {ok, []} -> ok;
                {ok, _} -> {error, rebar_base_dir_not_empty};
                {error, _} -> {error, cannot_read_rebar_base_dir}
            end;
        {ok, _} ->
            {error, invalid_rebar_base_dir};
        {error, _} ->
            {error, cannot_read_rebar_base_dir}
    end.

make_private_directory(Path) ->
    case file:make_dir(Path) of
        ok -> file:change_mode(Path, 8#700);
        {error, eexist} ->
            case file:read_file_info(Path) of
                {ok, #file_info{type = directory}} ->
                    case file:list_dir(Path) of
                        {ok, []} -> ok;
                        _ -> {error, private_directory_not_empty}
                    end;
                _ -> {error, private_path_exists}
            end;
        {error, _} -> {error, cannot_create_private_directory}
    end.

sanitize_environment(Keep) ->
    KeepNames = [Name || {Name, Value} <- Keep, Value =/= false],
    lists:foreach(
        fun({Name, _}) ->
            case lists:member(Name, KeepNames) of
                true -> ok;
                false -> _ = os:unsetenv(Name)
            end
        end,
        os:env()
    ),
    lists:foreach(
        fun
            ({Name, false}) -> _ = os:unsetenv(Name);
            ({Name, Value}) -> _ = os:putenv(Name, Value)
        end,
        Keep
    ).

preflight_toolchain(Root, Pins, BuildEnv) ->
    Escriptexe = maps:get(escript, BuildEnv),
    Rebar = maps:get(rebar3, BuildEnv),
    Env = maps:get(environment, BuildEnv),
    OtpCheck = run_process(
        Escriptexe, [filename:join(Root, "scripts/check_otp.escript")], Root, Env, true
    ),
    case OtpCheck of
        {ok, 0, _OtpOutput} ->
            RebarCheck = run_process(Rebar, ["version"], Root, Env, true),
            case RebarCheck of
                {ok, 0, RebarOutput} ->
                    ExpectedRebar = maps:get(<<"rebar">>, Pins),
                    case binary:match(RebarOutput, list_to_binary(["rebar ", ExpectedRebar])) of
                        nomatch -> {error, wrong_rebar3_version};
                        _ -> {ok, #{<<"otp">> => maps:get(<<"erlang">>, Pins),
                                    <<"rebar3">> => ExpectedRebar}}
                    end;
                _ -> {error, rebar3_version_check_failed}
            end;
        _ ->
            {error, otp_version_check_failed}
    end.

read_toolchain_pins(Root) ->
    Path = filename:join(Root, ".tool-versions"),
    case file:read_file(Path) of
        {ok, Bytes} ->
            Lines = string:split(binary_to_list(Bytes), "\n", all),
            Pins = lists:foldl(fun parse_pin/2, #{}, Lines),
            case lists:all(fun(Key) -> maps:is_key(Key, Pins) end,
                    [<<"erlang">>, <<"rebar">>, <<"elixir">>]) of
                true -> {ok, Pins};
                false -> {error, invalid_toolchain_pins}
            end;
        {error, _} -> {error, cannot_read_toolchain_pins}
    end.

parse_pin(Line0, Acc) ->
    Line = string:trim(hd(string:split(Line0, "#", leading))),
    case string:lexemes(Line, " \t\r") of
        [Name, Version] when Name =:= "erlang"; Name =:= "rebar"; Name =:= "elixir" ->
            Acc#{list_to_binary(Name) => list_to_binary(Version)};
        [] ->
            Acc;
        _ ->
            Acc
    end.

verify_candidate(Root, Revision, Phase) ->
    case {run_git(Root, ["rev-parse", "HEAD"]), run_git(Root, [
        "status", "--porcelain=v1", "--untracked-files=all", "--ignored=matching"
    ])} of
        {{ok, 0, Head0}, {ok, 0, Status0}} ->
            Head = string:trim(binary_to_list(Head0)),
            Status = binary_to_list(Status0),
            case Head =:= Revision of
                false -> {error, candidate_revision_mismatch};
                true when Phase =:= before, Status =/= [] ->
                    {error, candidate_checkout_not_clean};
                true when Phase =:= 'after' ->
                    case generated_only(Status) of
                        true -> ok;
                        false -> {error, candidate_inputs_changed}
                    end;
                true -> ok
            end;
        _ -> {error, cannot_verify_candidate}
    end.

run_git(Root, Args) ->
    case os:find_executable("git") of
        false -> {error, missing_git};
        Path -> run_process(filename:absname(Path), Args, Root, [], true)
    end.

generated_only(Status) ->
    Lines = string:split(Status, "\n", all),
    lists:all(
        fun
            ("") -> true;
            (Line) when length(Line) >= 4 ->
                Code = lists:sublist(Line, 2),
                Path = string:trim(lists:nthtail(3, Line), leading),
                (Code =:= "!!" andalso (
                    generated_path(Path) orelse
                    lists:prefix("_build/", Path) orelse
                    lists:prefix("_build-home/", Path) orelse
                    lists:prefix("_build-tmp/", Path)
                ))
                    orelse (Code =:= "??" andalso (
                        generated_path(Path) orelse
                        lists:prefix("_build/", Path) orelse
                        lists:prefix("_build-home/", Path) orelse
                        lists:prefix("_build-tmp/", Path)
                    ));
            (_) -> false
        end,
        Lines
    ).

generated_path(Path) ->
    Path =:= "_build/" orelse lists:any(
        fun(Allowed) ->
            lists:prefix(Allowed, Path) orelse
                (lists:prefix(Path, Allowed) andalso Path =:= "generated/")
        end,
        ?GENERATED_PATHS
    ).

verify_release_versions(Root) ->
    Config = filename:join(Root, "rebar.config"),
    case {application_manifest(Root), file:read_file(Config)} of
        {{ok, AppBytes}, {ok, ConfigBytes}} ->
            AppOk = re:run(AppBytes, "\\{vsn,\\s*\"1\\.0\\.0\"\\}", [{capture, none}]) =:= match,
            RelxOk = re:run(
                ConfigBytes, "\\{release,\\s*\\{opendsc,\\s*\"1\\.0\\.0\"\\}",
                [{capture, none}]
            ) =:= match,
            case AppOk andalso RelxOk of
                true -> ok;
                false -> {error, release_version_metadata_mismatch}
            end;
        _ -> {error, cannot_read_release_version_metadata}
    end.

application_manifest(Root) ->
    Relocated = filename:join([Root, "apps", "opendsc", "src", "opendsc.app.src"]),
    case file:read_file(Relocated) of
        {error, enoent} -> file:read_file(filename:join([Root, "src", "opendsc.app.src"]));
        Result -> Result
    end.

ct_directories(Root) ->
    case file:consult(filename:join(Root, "rebar.config")) of
        {ok, Terms} ->
            Profiles = proplists:get_value(profiles, Terms, []),
            TestProfile = proplists:get_value(test, Profiles, []),
            CtOptions = proplists:get_value(ct_opts, TestProfile, []),
            Directories = proplists:get_value(dir, CtOptions, undefined),
            validate_ct_directories(Root, Directories);
        {error, _} ->
            {error, cannot_read_rebar_config}
    end.

validate_ct_directories(Root, Directories) when is_list(Directories), Directories =/= [] ->
    Valid = lists:all(
        fun(Directory) ->
            is_list(Directory) andalso filename:pathtype(Directory) =:= relative andalso
                lists:prefix("test/", Directory) andalso
                filelib:is_dir(filename:join(Root, Directory))
        end,
        Directories
    ),
    case Valid andalso length(Directories) =:= length(lists:usort(Directories)) of
        true -> {ok, Directories};
        false -> {error, invalid_ct_directories}
    end;
validate_ct_directories(_, _) ->
    {error, missing_ct_directories}.

inventory_suites(Root, BaseDir, Directories) ->
    case suite_sources(Root, Directories) of
        {ok, Sources} ->
            case suite_beams(BaseDir) of
                {ok, Beams} ->
                    inventory_by_directory(Root, Sources, Beams, Directories, []);
                {error, _} = Error -> Error
            end;
        {error, _} = Error -> Error
    end.

suite_sources(Root, Directories) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) -> Error;
            (Directory, {ok, Acc}) ->
                Path = filename:join(Root, Directory),
                Files = lists:sort(filelib:fold_files(
                    Path, ".*_SUITE\\.erl$", true, fun(File, Items) -> [File | Items] end, []
                )),
                add_suite_sources(Directory, Files, Acc)
        end,
        {ok, #{}},
        Directories
    ).

add_suite_sources(_, [], Acc) ->
    {ok, Acc};
add_suite_sources(Directory, [Path | Rest], Acc) ->
    Module = filename:basename(Path, ".erl"),
    case maps:is_key(Module, Acc) of
        true -> {error, duplicate_suite_module};
        false ->
            add_suite_sources(Directory, Rest, Acc#{Module => {Directory, Path}})
    end.

suite_beams(BaseDir) ->
    Files = lists:sort(filelib:fold_files(
        BaseDir,
        ".*_SUITE\\.beam$",
        true,
        fun(Path, Acc) -> [Path | Acc] end,
        []
    )),
    lists:foldl(
        fun
            (_, {error, _} = Error) -> Error;
            (Path, {ok, Acc}) ->
                case beam_lib:chunks(Path, [exports]) of
                    {ok, {Module, _}} ->
                        _ = code:add_patha(filename:dirname(Path)),
                        case maps:is_key(atom_to_list(Module), Acc) of
                            true -> {error, duplicate_compiled_suite};
                            false -> {ok, Acc#{atom_to_list(Module) => Module}}
                        end;
                    _ -> {error, invalid_compiled_suite}
                end
        end,
        {ok, #{}},
        Files
    ).

inventory_by_directory(Root, Sources, Beams, Directories, Acc) ->
    case lists:sort(maps:keys(Sources)) =:= lists:sort(maps:keys(Beams)) of
        false -> {error, suite_source_beam_mismatch};
        true ->
            inventory_directories(Root, Sources, Beams, Directories, Acc)
    end.

inventory_directories(_, _, _, [], Acc) ->
    {ok, lists:reverse(Acc)};
inventory_directories(Root, Sources, Beams, [Directory | Rest], Acc) ->
    Modules = lists:sort([
        Module || {Module, {SourceDirectory, _}} <- maps:to_list(Sources),
            SourceDirectory =:= Directory
    ]),
    case inventory_module_list(Modules, Sources, Beams, 0) of
        {ok, CaseCount} ->
            Entry = #{
                <<"directory">> => list_to_binary(Directory),
                <<"suite_count">> => length(Modules),
                <<"declared_case_count">> => CaseCount
            },
            inventory_directories(Root, Sources, Beams, Rest, [Entry | Acc]);
        {error, _} = Error -> Error
    end.

inventory_module_list([], _, _, Count) ->
    {ok, Count};
inventory_module_list([Name | Rest], Sources, Beams, Count) ->
    Module = maps:get(Name, Beams),
    {_, SourcePath} = maps:get(Name, Sources),
    case load_suite(Module, SourcePath) of
        {ok, All, Groups, Exports} ->
            case count_references(All, Groups, Exports) of
                {ok, Cases} ->
                    inventory_module_list(Rest, Sources, Beams, Count + Cases);
                {error, _} = Error -> Error
            end;
        {error, _} = Error -> Error
    end.

load_suite(Module, SourcePath) ->
    case code:ensure_loaded(Module) of
        {module, Module} ->
            case erlang:function_exported(Module, all, 0) of
                false -> {error, suite_missing_all};
                true ->
                    try
                        All = apply(Module, all, []),
                        Groups =
                            case erlang:function_exported(Module, groups, 0) of
                                true -> apply(Module, groups, []);
                                false -> []
                            end,
                        Exports = Module:module_info(exports),
                        true = is_list(All),
                        true = is_list(Groups),
                        _ = SourcePath,
                        {ok, All, Groups, Exports}
                    catch
                        _:_ -> {error, suite_declaration_failed}
                    end
            end;
        _ -> {error, suite_load_failed}
    end.

count_references(All, Groups0, Exports) ->
    case group_map(Groups0, #{}) of
        {ok, Groups} -> count_items(All, Groups, Exports, [], 0);
        {error, _} = Error -> Error
    end.

group_map([], Groups) ->
    {ok, Groups};
group_map([{Name, Properties, Items} | Rest], Groups) when
    is_atom(Name), is_list(Properties), is_list(Items)
->
    case maps:is_key(Name, Groups) of
        true -> {error, duplicate_group_name};
        false -> group_map(Rest, Groups#{Name => Items})
    end;
group_map(_, _) ->
    {error, malformed_group_declaration}.

count_items([], _, _, _, Count) ->
    {ok, Count};
count_items([Item | Rest], Groups, Exports, Stack, Count) ->
    case count_item(Item, Groups, Exports, Stack) of
        {ok, ItemCount} -> count_items(Rest, Groups, Exports, Stack, Count + ItemCount);
        {error, _} = Error -> Error
    end;
count_items(_, _, _, _, _) ->
    {error, malformed_test_declaration}.

count_item({group, Name}, Groups, Exports, Stack) when is_atom(Name) ->
    count_group(Name, Groups, Exports, Stack);
count_item({group, Name, Properties}, Groups, Exports, Stack) when
    is_atom(Name), is_list(Properties)
->
    count_group(Name, Groups, Exports, Stack);
count_item(Name, _, Exports, _) when is_atom(Name) ->
    case lists:member({Name, 1}, Exports) of
        true -> {ok, 1};
        false -> {error, unknown_test_case}
    end;
count_item(_, _, _, _) ->
    {error, malformed_test_reference}.

count_group(Name, Groups, Exports, Stack) ->
    case lists:member(Name, Stack) of
        true -> {error, cyclic_group_reference};
        false ->
            case maps:find(Name, Groups) of
                {ok, Items} -> count_items(Items, Groups, Exports, [Name | Stack], 0);
                error -> {error, unknown_group_reference}
            end
    end.

analyze_coverage(Root, BaseDir) ->
    Exports = [
        filename:join([BaseDir, "test", "cover", "eunit.coverdata"]),
        filename:join([BaseDir, "test", "cover", "ct.coverdata"])
    ],
    case fresh_exports(Exports) of
        ok ->
            case source_modules(Root) of
                {ok, Modules} ->
                    cover_snapshot(BaseDir, Modules);
                {error, _} = Error -> Error
            end;
        {error, _} = Error -> Error
    end.

fresh_exports(Paths) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) -> Error;
            (Path, ok) ->
                case file:read_file_info(Path) of
                    {ok, #file_info{type = regular, size = Size}} when Size > 0 -> ok;
                    _ -> {error, missing_or_invalid_coverage_export}
                end
        end,
        ok,
        Paths
    ).

source_modules(Root) ->
    case {file:consult(filename:join(Root, "rebar.config")), source_directories(Root)} of
        {{ok, Terms}, {ok, Directories}} ->
            Excluded = proplists:get_value(cover_excl_mods, Terms, []),
            Sources = lists:foldl(
                fun(Directory, Acc) ->
                    filelib:fold_files(
                        Directory,
                        ".*\\.erl$",
                        true,
                        fun(Path, Names) ->
                            [list_to_atom(filename:basename(Path, ".erl")) | Names]
                        end,
                        Acc
                    )
                end,
                [],
                Directories
            ),
            Modules = lists:sort(lists:subtract(lists:usort(Sources), Excluded)),
            case Modules of
                [] -> {error, no_handwritten_modules};
                _ -> {ok, Modules}
            end;
        {{error, _}, _} -> {error, cannot_read_rebar_config};
        {_, {error, _}} -> {error, cannot_read_source_tree}
    end.

source_directories(Root) ->
    Manifest = filename:join([Root, "apps", "opendsc", "src", "opendsc.app.src"]),
    case file:read_file_info(Manifest) of
        {ok, #file_info{type = regular}} ->
            {ok, [
                filename:join([Root, "apps", "opendsc", "src"]),
                filename:join([Root, "apps", "opendsc_diameter", "src"])
            ]};
        {error, enoent} ->
            {ok, [filename:join(Root, "src")]};
        _ ->
            {error, invalid_application_manifest}
    end.

cover_snapshot(BaseDir, Modules) ->
    case cover:start() of
        {ok, _} ->
            try
                case compile_coverage_modules(BaseDir, Modules) of
                    ok ->
                        Exports = [
                            filename:join([BaseDir, "test", "cover", "eunit.coverdata"]),
                            filename:join([BaseDir, "test", "cover", "ct.coverdata"])
                        ],
                        case import_coverage(Exports) of
                            ok -> line_coverage(Modules, []);
                            {error, _} = Error -> Error
                        end;
                    {error, _} = Error -> Error
                end
            after
                _ = cover:stop()
            end;
        _ -> {error, cannot_start_cover}
    end.

compile_coverage_modules(_, []) ->
    ok;
compile_coverage_modules(BaseDir, [Module | Rest]) ->
    case coverage_beam(BaseDir, Module) of
        {ok, Beam} ->
            case cover:compile_beam(Beam) of
                {ok, Module} -> compile_coverage_modules(BaseDir, Rest);
                _ -> {error, module_not_instrumented}
            end;
        {error, _} = Error ->
            Error
    end.

coverage_beam(BaseDir, Module) ->
    Beams = [
        filename:join([BaseDir, "test", "lib", App, "ebin", atom_to_list(Module) ++ ".beam"])
     || App <- ["opendsc", "opendsc_diameter"]
    ],
    case [Beam || Beam <- Beams, filelib:is_regular(Beam)] of
        [Beam] -> {ok, Beam};
        _ -> {error, module_not_instrumented}
    end.

import_coverage([]) ->
    ok;
import_coverage([Path | Rest]) ->
    case cover:import(Path) of
        ok -> import_coverage(Rest);
        _ -> {error, cannot_import_coverage_export}
    end.

line_coverage([], Acc) ->
    {ok, lists:reverse(Acc)};
line_coverage([Module | Rest], Acc) ->
    case cover:analyse(Module, coverage, line) of
        {ok, Lines} when is_list(Lines), Lines =/= [] ->
            case line_counts(Module, Lines) of
                {ok, Covered, Executable} when Executable > 0 ->
                    Percent = round(Covered * 10000 / Executable) / 100,
                    Entry = #{
                        <<"module">> => atom_to_binary(Module, utf8),
                        <<"covered_lines">> => Covered,
                        <<"executable_lines">> => Executable,
                        <<"percent">> => Percent
                    },
                    line_coverage(Rest, [Entry | Acc]);
                _ -> {error, invalid_module_line_coverage}
            end;
        _ -> {error, missing_module_line_coverage}
    end.

line_counts(Module, Lines) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) -> Error;
            ({{DataModule, _Line}, {Covered, _Uncovered}}, {ok, Count, Total})
                when is_integer(Covered), Covered >= 0 ->
                case DataModule =:= Module of
                    true -> {ok, Count + bool_int(Covered > 0), Total + 1};
                    false -> {error, invalid_line_data}
                end;
            (_, {ok, _, _}) ->
                {error, invalid_line_data}
        end,
        {ok, 0, 0},
        Lines
    ).

bool_int(true) -> 1;
bool_int(false) -> 0.

incomplete_reason(Commands, Inventory, Coverage) ->
    case maps:get(<<"outcome">>, maps:get(preflight, Commands)) of
        <<"failed">> ->
            test_profile_compile_failed;
        _ ->
            case maps:get(<<"outcome">>, maps:get(compile, Commands)) of
                <<"failed">> ->
                    compile_command_failed;
                _ ->
                    case {Inventory, Coverage} of
                        {{error, Reason}, _} ->
                            Reason;
                        {_, {error, Reason}} ->
                            Reason;
                        _ ->
                            case [
                                Key || Key <- [eunit, common_test, coverage],
                                    not complete_command_state(maps:get(Key, Commands))
                            ] of
                                [eunit | _] -> eunit_command_failed;
                                [common_test | _] -> common_test_command_failed;
                                [coverage | _] -> coverage_command_failed;
                                _ -> incomplete_evidence
                            end
                    end
            end
    end.

complete_evidence(Commands, {ok, _}, {ok, Modules}) ->
    Modules =/= [] andalso
        lists:all(
            fun(Key) -> complete_command_state(maps:get(Key, Commands)) end,
            [compile, eunit, common_test, coverage]
        );
complete_evidence(_, _, _) ->
    false.

complete_command_state(#{<<"outcome">> := <<"passed">>, <<"exit_status">> := 0}) ->
    true;
complete_command_state(
    #{<<"outcome">> := <<"failed">>, <<"exit_status">> := Status}
) when is_integer(Status), Status > 0 ->
    true;
complete_command_state(_) ->
    false.

baseline_report(Revision, Toolchain, Commands, {ok, Inventory}, {ok, Modules}, Interop) ->
    #{
        <<"schema_version">> => <<"1">>,
        <<"generated_at">> => utc_timestamp(),
        <<"baseline">> => #{
            <<"revision">> => list_to_binary(Revision),
            <<"tag">> => null,
            <<"status">> => <<"provisional">>,
            <<"release_verification">> => <<"not_established">>
        },
        <<"toolchain">> => Toolchain,
        <<"compile">> => maps:get(compile, Commands),
        <<"eunit">> => maps:get(eunit, Commands),
        <<"common_test">> => #{
            <<"outcome">> => maps:get(<<"outcome">>, maps:get(common_test, Commands)),
            <<"exit_status">> => maps:get(<<"exit_status">>, maps:get(common_test, Commands)),
            <<"directories">> => Inventory
        },
        <<"inventory_environment">> => #{
            <<"opendsc_run_netns">> => <<"unset">>,
            <<"other_environment">> => <<
                "cleared except PATH, HOME, TMPDIR, DBUS_SESSION_BUS_ADDRESS, XDG_RUNTIME_DIR, ERL_CRASH_DUMP, ERL_CRASH_DUMP_BYTES, REBAR_BASE_DIR"
            >>
        },
        <<"coverage">> => #{
            <<"outcome">> => maps:get(<<"outcome">>, maps:get(coverage, Commands)),
            <<"exit_status">> => maps:get(<<"exit_status">>, maps:get(coverage, Commands)),
            <<"exports">> => [<<"eunit.coverdata">>, <<"ct.coverdata">>],
            <<"modules">> => Modules
        },
        <<"interop">> => Interop
    }.

read_interop(Path, Revision) ->
    case read_json(Path) of
        {ok, Value} when is_map(Value) -> normalize_interop(Value, Revision);
        _ -> {error, invalid_interop_evidence}
    end.

normalize_interop(Input, Revision) ->
    Allowed = [
        <<"status">>, <<"reason">>, <<"run_url">>, <<"tested_commit">>, <<"verified_at">>,
        <<"verification_source">>, <<"repository">>, <<"workflow_path">>, <<"event">>,
        <<"branch">>, <<"run_status">>, <<"conclusion">>
    ],
    case lists:all(fun(Key) -> lists:member(Key, Allowed) end, maps:keys(Input)) of
        false -> {error, invalid_interop_evidence};
        true ->
            case maps:get(<<"status">>, Input, undefined) of
                <<"unavailable">> -> normalize_unavailable(Input, Revision);
                <<"success">> -> normalize_verified_interop(Input, Revision, success);
                <<"failure">> -> normalize_verified_interop(Input, Revision, failure);
                _ -> {error, invalid_interop_evidence}
            end
    end.

normalize_unavailable(Input, Revision) ->
    Reason = maps:get(<<"reason">>, Input, undefined),
    RunSha = maps:get(<<"tested_commit">>, Input, null),
    RunUrl = maps:get(<<"run_url">>, Input, null),
    case safe_reason(Reason) andalso valid_optional_run(RunSha, RunUrl, Revision) of
        true ->
            {ok, #{
                <<"status">> => <<"unavailable">>,
                <<"reason">> => Reason,
                <<"run_url">> => RunUrl,
                <<"tested_commit">> => RunSha
            }};
        false -> {error, invalid_interop_evidence}
    end.

normalize_verified_interop(Input, Revision, Status) ->
    Reason = maps:get(<<"reason">>, Input, null),
    Conclusion = maps:get(<<"conclusion">>, Input, undefined),
    Sha = maps:get(<<"tested_commit">>, Input, undefined),
    RunUrl = maps:get(<<"run_url">>, Input, undefined),
    VerifiedAt = maps:get(<<"verified_at">>, Input, undefined),
    Source = maps:get(<<"verification_source">>, Input, undefined),
    SuccessfulConclusion =
        (Status =:= success andalso Conclusion =:= <<"success">> andalso
            (Reason =:= null orelse safe_reason(Reason))) orelse
            (Status =:= failure andalso Conclusion =/= <<"success">> andalso
                safe_reason(Reason)),
    CorrectMetadata =
        maps:get(<<"repository">>, Input, undefined) =:= list_to_binary(?REPOSITORY) andalso
            maps:get(<<"workflow_path">>, Input, undefined) =:= list_to_binary(?INTEROP_WORKFLOW)
            andalso maps:get(<<"event">>, Input, undefined) =:= <<"workflow_dispatch">> andalso
            maps:get(<<"branch">>, Input, undefined) =:= <<"main">> andalso
            maps:get(<<"run_status">>, Input, undefined) =:= <<"completed">>,
    case SuccessfulConclusion andalso CorrectMetadata andalso Sha =:= list_to_binary(Revision)
        andalso valid_run_url(RunUrl) andalso safe_timestamp(VerifiedAt)
        andalso safe_source(Source) of
        true ->
            {ok, #{
                <<"status">> => atom_to_binary(Status, utf8),
                <<"reason">> => Reason,
                <<"run_url">> => RunUrl,
                <<"tested_commit">> => Sha,
                <<"verified_at">> => VerifiedAt,
                <<"verification_source">> => Source,
                <<"repository">> => list_to_binary(?REPOSITORY),
                <<"workflow_path">> => list_to_binary(?INTEROP_WORKFLOW),
                <<"event">> => <<"workflow_dispatch">>,
                <<"branch">> => <<"main">>,
                <<"run_status">> => <<"completed">>,
                <<"conclusion">> => Conclusion
            }};
        false -> {error, invalid_interop_evidence}
    end.

valid_optional_run(null, null, _) -> true;
valid_optional_run(Sha, RunUrl, Revision) ->
    Sha =:= list_to_binary(Revision) andalso valid_run_url(RunUrl).

valid_run_url(Value) when is_binary(Value) ->
    Size = byte_size(Value),
    Size > byte_size(list_to_binary(?INTEROP_RUN_PREFIX)) andalso
        binary:longest_common_prefix([Value, list_to_binary(?INTEROP_RUN_PREFIX)]) =:=
            byte_size(list_to_binary(?INTEROP_RUN_PREFIX)) andalso
        re:run(Value, "^https://github\\.com/bertuola/OpenDSC/actions/runs/[0-9]+$", [
            {capture, none}
        ]) =:= match;
valid_run_url(_) ->
    false.

safe_timestamp(Value) when is_binary(Value) ->
    re:run(Value, "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", [
        {capture, none}
    ]) =:= match;
safe_timestamp(_) ->
    false.

safe_source(Value) when is_binary(Value), byte_size(Value) =< 300 ->
    Value =:= <<"GitHub Actions API">> orelse
        re:run(Value, "^https://api\\.github\\.com/repos/bertuola/OpenDSC/actions/runs/[0-9]+$", [
            {capture, none}
        ]) =:= match;
safe_source(_) ->
    false.

safe_reason(Value) when is_binary(Value), byte_size(Value) > 0, byte_size(Value) =< 500 ->
    binary:match(Value, <<"\n">>) =:= nomatch andalso
        binary:match(Value, <<"\r">>) =:= nomatch andalso
        re:run(Value,
            "(?i)(gh[opusr]_[A-Za-z0-9_]{20,}|AKIA[A-Z0-9]{16}|Bearer[ ]+[A-Za-z0-9._-]{12,}|-----BEGIN[^-]*PRIVATE KEY-----)",
            [{capture, none}]
        ) =:= nomatch;
safe_reason(_) ->
    false.

fixture(Path) ->
    case read_json(Path) of
        {ok, Input} when is_map(Input) ->
            case fixture_result(Input) of
                {ok, Output} -> io:format("~ts~n", [json:encode(Output)]);
                {error, _} -> invalid_fixture()
            end;
        _ -> invalid_fixture()
    end.

invalid_fixture() ->
    io:put_chars(standard_error, "invalid_fixture\n"),
    halt(1).

fixture_result(Input) ->
    Allowed = [
        <<"all">>, <<"groups">>, <<"cases">>, <<"coverage">>, <<"interop">>,
        <<"revision">>, <<"expected">>
    ],
    case lists:all(fun(Key) -> lists:member(Key, Allowed) end, maps:keys(Input)) of
        false -> {error, unknown_fixture_field};
        true ->
            case {
                fixture_inventory(Input),
                fixture_coverage(Input),
                fixture_interop(Input)
            } of
                {{ok, CaseCount}, {ok, ModuleCoverage}, {ok, Interop}} ->
                    Result0 = #{
                        <<"declared_case_count">> => CaseCount,
                        <<"module_coverage">> => ModuleCoverage
                    },
                    Result =
                        case Interop of
                            null -> Result0;
                            _ -> Result0#{<<"interop">> => Interop}
                        end,
                    case fixture_expectations(maps:get(<<"expected">>, Input, #{}), Result) of
                        true -> {ok, Result};
                        false -> {error, expectation_mismatch}
                    end;
                _ -> {error, invalid_fixture}
            end
    end.

fixture_interop(Input) ->
    case maps:find(<<"interop">>, Input) of
        error ->
            {ok, null};
        {ok, Interop} when is_map(Interop) ->
            Revision = maps:get(<<"revision">>, Input, undefined),
            case is_binary(Revision) andalso valid_revision(binary_to_list(Revision)) of
                true -> normalize_interop(Interop, binary_to_list(Revision));
                false -> {error, invalid_fixture_revision}
            end;
        _ ->
            {error, invalid_fixture_interop}
    end.

fixture_inventory(Input) ->
    All = maps:get(<<"all">>, Input, undefined),
    Groups0 = maps:get(<<"groups">>, Input, undefined),
    Cases0 = maps:get(<<"cases">>, Input, undefined),
    case {is_list(All), is_map(Groups0), is_list(Cases0)} of
        {true, true, true} ->
            Groups = maps:map(fun(_, Items) -> Items end, Groups0),
            Cases = lists:usort(Cases0),
            case count_fixture_items(All, Groups, Cases, [], 0) of
                {ok, Count} -> {ok, Count};
                {error, _} = Error -> Error
            end;
        _ -> {error, invalid_inventory_fixture}
    end.

count_fixture_items([], _, _, _, Count) ->
    {ok, Count};
count_fixture_items([Item | Rest], Groups, Cases, Stack, Count) ->
    case count_fixture_item(Item, Groups, Cases, Stack) of
        {ok, ItemCount} -> count_fixture_items(Rest, Groups, Cases, Stack, Count + ItemCount);
        {error, _} = Error -> Error
    end;
count_fixture_items(_, _, _, _, _) ->
    {error, invalid_fixture_items}.

count_fixture_item(#{<<"case">> := Name} = Item, _, Cases, _) when map_size(Item) =:= 1 ->
    case lists:member(Name, Cases) of
        true -> {ok, 1};
        false -> {error, unknown_fixture_case}
    end;
count_fixture_item(#{<<"group">> := Name} = Item, Groups, Cases, Stack) when
    map_size(Item) =:= 1, is_binary(Name)
->
    case lists:member(Name, Stack) of
        true -> {error, fixture_group_cycle};
        false ->
            case maps:find(Name, Groups) of
                {ok, Items} when is_list(Items) ->
                    count_fixture_items(Items, Groups, Cases, [Name | Stack], 0);
                _ -> {error, unknown_fixture_group}
            end
    end;
count_fixture_item(_, _, _, _) ->
    {error, invalid_fixture_item}.

fixture_coverage(Input) ->
    case maps:find(<<"coverage">>, Input) of
        error -> {ok, #{}};
        {ok, #{<<"eunit">> := Eunit, <<"common_test">> := Ct}} when
            is_map(Eunit), is_map(Ct)
->
            combine_fixture_coverage(Eunit, Ct);
        _ -> {error, malformed_coverage_fixture}
    end.

combine_fixture_coverage(Eunit, Ct) ->
    Modules = lists:usort(maps:keys(Eunit) ++ maps:keys(Ct)),
    case lists:sort(maps:keys(Eunit)) =:= lists:sort(maps:keys(Ct)) of
        false -> {error, fixture_missing_export_module};
        true -> combine_fixture_modules(Modules, Eunit, Ct, #{})
    end.

combine_fixture_modules([], _, _, Acc) ->
    {ok, Acc};
combine_fixture_modules([Module | Rest], Eunit, Ct, Acc) ->
    case {fixture_lines(maps:get(Module, Eunit)), fixture_lines(maps:get(Module, Ct))} of
        {{ok, LinesE}, {ok, LinesC}} when map_size(LinesE) > 0, map_size(LinesE) =:= map_size(LinesC) ->
            case lists:sort(maps:keys(LinesE)) =:= lists:sort(maps:keys(LinesC)) of
                true ->
                    Covered = length([
                        Line || {Line, HitsE} <- maps:to_list(LinesE),
                            HitsE + maps:get(Line, LinesC) > 0
                    ]),
                    Total = map_size(LinesE),
                    Value = #{
                        <<"covered_lines">> => Covered,
                        <<"executable_lines">> => Total,
                        <<"percent">> => round(Covered * 10000 / Total) / 100
                    },
                    combine_fixture_modules(Rest, Eunit, Ct, Acc#{Module => Value});
                false -> {error, fixture_line_sets_differ}
            end;
        _ -> {error, fixture_invalid_line_data}
    end.

fixture_lines(Entries) when is_list(Entries) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) -> Error;
            (#{<<"line">> := Line, <<"hits">> := Hits} = Entry, {ok, Acc})
                when map_size(Entry) =:= 2, is_integer(Line), Line > 0,
                    is_integer(Hits), Hits >= 0 ->
                case maps:is_key(Line, Acc) of
                    true -> {error, duplicate_fixture_line};
                    false -> {ok, Acc#{Line => Hits}}
                end;
            (_, {ok, _}) -> {error, malformed_fixture_line}
        end,
        {ok, #{}},
        Entries
    );
fixture_lines(_) ->
    {error, invalid_fixture_lines}.

fixture_expectations(Expected, Result) when is_map(Expected) ->
    ValidExpectedKeys = [
        <<"declared_case_count">>, <<"module_coverage">>, <<"interop_status">>
    ],
    ValidExpected = lists:all(
        fun(Key) -> lists:member(Key, ValidExpectedKeys) end,
        maps:keys(Expected)
    ),
    CountMatches =
        case maps:find(<<"declared_case_count">>, Expected) of
            {ok, Count} -> maps:get(<<"declared_case_count">>, Result) =:= Count;
            error -> true
        end,
    ExpectedCoverage = maps:get(<<"module_coverage">>, Expected, #{}),
    CoverageMatches =
        is_map(ExpectedCoverage) andalso lists:all(
            fun({Module, _Fields}) ->
                case {maps:find(Module, ExpectedCoverage), maps:find(Module,
                    maps:get(<<"module_coverage">>, Result))} of
                    {{ok, ExpectedFields}, {ok, ActualFields}} when is_map(ExpectedFields) ->
                        lists:all(
                            fun({Key, Value}) -> maps:get(Key, ActualFields, undefined) =:= Value end,
                            maps:to_list(ExpectedFields)
                        );
                    _ -> false
                end
            end,
            maps:to_list(ExpectedCoverage)
        ),
    InteropMatches =
        case maps:find(<<"interop_status">>, Expected) of
            {ok, Status} ->
                maps:get(<<"status">>, maps:get(<<"interop">>, Result, #{}), undefined) =:=
                    Status;
            error -> true
        end,
    ValidExpected andalso CountMatches andalso CoverageMatches andalso InteropMatches;
fixture_expectations(_, _) ->
    false.

read_json(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} ->
            try json:decode(Bytes) of
                Value -> {ok, Value}
            catch
                _:_ -> {error, malformed_json}
            end;
        {error, _} ->
            {error, cannot_read_json}
    end.

run_finalization(Options) ->
    Root = maps:get(repo_root, Options),
    Revision = maps:get(revision, Options),
    Diagnostic = maps:get(diagnostic, Options),
    case verify_candidate(Root, Revision, 'after') of
        ok ->
            case {verify_release_versions(Root), tag_revision(Root)} of
                {ok, {ok, Revision}} ->
                    finalize_report(Options);
                {ok, {ok, _}} ->
                    write_failure_diagnostic(
                        Diagnostic, Revision, baseline_tag_mismatch, empty_commands()
                    );
                {ok, {error, _}} ->
                    write_failure_diagnostic(
                        Diagnostic, Revision, missing_local_baseline_tag, empty_commands()
                    );
                {{error, Reason}, _} ->
                    write_failure_diagnostic(Diagnostic, Revision, Reason, empty_commands())
            end;
        {error, Reason} ->
            write_failure_diagnostic(Diagnostic, Revision, Reason, empty_commands())
    end.

tag_revision(Root) ->
    case run_git(Root, ["rev-parse", "refs/tags/v1.0.0^{}"]) of
        {ok, 0, Output} -> {ok, string:trim(binary_to_list(Output))};
        _ -> {error, missing_tag}
    end.

finalize_report(Options) ->
    ProvisionalPath = maps:get(finalize, Options),
    Revision = maps:get(revision, Options),
    Root = maps:get(repo_root, Options),
    case read_json(ProvisionalPath) of
        {ok, Report} when is_map(Report) ->
            case valid_provisional_report(Report, Revision, Root) of
                true ->
                    Baseline = maps:get(<<"baseline">>, Report),
                    Final = Report#{
                        <<"baseline">> => Baseline#{
                            <<"status">> => <<"final">>,
                            <<"tag">> => <<"v1.0.0">>
                        },
                        <<"finalized_at">> => utc_timestamp()
                    },
                    write_success_report(maps:get(output, Options), Final);
                false ->
                    write_failure_diagnostic(
                        maps:get(diagnostic, Options),
                        Revision,
                        invalid_provisional_report,
                        empty_commands()
                    )
            end;
        _ ->
            write_failure_diagnostic(
                maps:get(diagnostic, Options),
                Revision,
                cannot_read_provisional_report,
                empty_commands()
            )
    end.

valid_provisional_report(Report, Revision, Root) ->
    Baseline = maps:get(<<"baseline">>, Report, #{}),
    Commands = [
        maps:get(Key, Report, #{})
        || Key <- [<<"compile">>, <<"eunit">>, <<"common_test">>, <<"coverage">>]
    ],
    CommandsComplete = lists:all(fun complete_command_state/1, Commands),
    case {read_toolchain_pins(Root), ct_directories(Root), source_modules(Root)} of
        {{ok, Pins}, {ok, ConfiguredDirectories}, {ok, SourceModules}} ->
            maps:get(<<"schema_version">>, Report, undefined) =:= <<"1">> andalso
                safe_timestamp(maps:get(<<"generated_at">>, Report, undefined)) andalso
                maps:get(<<"revision">>, Baseline, undefined) =:= list_to_binary(Revision) andalso
                maps:get(<<"tag">>, Baseline, undefined) =:= null andalso
                maps:get(<<"status">>, Baseline, undefined) =:= <<"provisional">> andalso
                maps:get(<<"release_verification">>, Baseline, undefined) =:=
                    <<"not_established">> andalso
                valid_report_toolchain(maps:get(<<"toolchain">>, Report, #{}), Pins) andalso
                CommandsComplete andalso
                valid_directory_inventory(
                    maps:get(<<"directories">>, maps:get(<<"common_test">>, Report, #{}), undefined),
                    ConfiguredDirectories
                ) andalso
                valid_coverage_modules(
                    maps:get(<<"modules">>, maps:get(<<"coverage">>, Report, #{}), undefined),
                    SourceModules
                ) andalso
                valid_interop_report(maps:get(<<"interop">>, Report, #{}), Revision);
        _ ->
            false
    end.

valid_report_toolchain(Toolchain, Pins) when is_map(Toolchain) ->
    maps:get(<<"otp">>, Toolchain, undefined) =:= maps:get(<<"erlang">>, Pins) andalso
        maps:get(<<"rebar3">>, Toolchain, undefined) =:= maps:get(<<"rebar">>, Pins);
valid_report_toolchain(_, _) ->
    false.

valid_directory_inventory(Entries, Configured) when is_list(Entries) ->
    Paths = [maps:get(<<"directory">>, Entry, undefined) || Entry <- Entries, is_map(Entry)],
    length(Paths) =:= length(Entries) andalso
        lists:sort(Paths) =:= lists:sort([list_to_binary(Path) || Path <- Configured]) andalso
        lists:all(
            fun(Entry) ->
                is_map(Entry) andalso
                    is_integer(maps:get(<<"suite_count">>, Entry, invalid)) andalso
                    maps:get(<<"suite_count">>, Entry, invalid) >= 0 andalso
                    is_integer(maps:get(<<"declared_case_count">>, Entry, invalid)) andalso
                    maps:get(<<"declared_case_count">>, Entry, invalid) >= 0
            end,
            Entries
        );
valid_directory_inventory(_, _) ->
    false.

valid_coverage_modules(Entries, SourceModules) when is_list(Entries) ->
    Expected = lists:sort([atom_to_binary(Module, utf8) || Module <- SourceModules]),
    Names = [maps:get(<<"module">>, Entry, undefined) || Entry <- Entries, is_map(Entry)],
    length(Names) =:= length(Entries) andalso lists:sort(Names) =:= Expected andalso
        length(Names) =:= length(lists:usort(Names)) andalso
        lists:all(
            fun(Entry) ->
                Covered = maps:get(<<"covered_lines">>, Entry, invalid),
                Executable = maps:get(<<"executable_lines">>, Entry, invalid),
                Percent = maps:get(<<"percent">>, Entry, invalid),
                is_integer(Covered) andalso Covered >= 0 andalso is_integer(Executable) andalso
                    Executable > 0 andalso Covered =< Executable andalso
                    is_number(Percent) andalso Percent >= 0 andalso Percent =< 100 andalso
                    Percent =:= round(Covered * 10000 / Executable) / 100
            end,
            Entries
        );
valid_coverage_modules(_, _) ->
    false.

valid_interop_report(Interop, Revision) when is_map(Interop) ->
    case normalize_interop(Interop, Revision) of
        {ok, Normalized} -> Normalized =:= Interop;
        {error, _} -> false
    end;
valid_interop_report(_, _) ->
    false.

write_success_report(Path, Report) ->
    case atomic_write_new(Path, [json:encode(Report), $\n]) of
        ok ->
            io:format("Baseline evidence written: ~ts~n", [Path]),
            halt(0);
        {error, _} ->
            io:put_chars(standard_error, "Cannot atomically write baseline report\n"),
            halt(1)
    end.

write_failure_diagnostic(undefined, _, Reason, Commands) ->
    _ = Commands,
    io:format(standard_error, "Baseline run incomplete: ~ts; diagnostic path unavailable~n", [
        reason_text(Reason)
    ]),
    halt(1);
write_failure_diagnostic(Path, Revision0, Reason, Commands) ->
    Revision = nullable_revision(Revision0),
    Diagnostic = #{
        <<"revision">> => Revision,
        <<"outcome">> => <<"incomplete">>,
        <<"cause">> => reason_text(Reason),
        <<"commands">> => #{
            <<"eunit">> => maps:get(eunit, Commands),
            <<"common_test">> => maps:get(common_test, Commands),
            <<"coverage">> => maps:get(coverage, Commands),
            <<"compile">> => maps:get(compile, Commands),
            <<"preflight">> => maps:get(preflight, Commands)
        }
    },
    case atomic_write_new(Path, [json:encode(Diagnostic), $\n]) of
        ok ->
            io:format(standard_error, "Baseline run incomplete; diagnostic: ~ts~n", [Path]),
            halt(1);
        {error, _} ->
            io:format(standard_error,
                "Baseline run incomplete: ~ts; diagnostic write failed; command outcomes: ~tp~n",
                [reason_text(Reason), diagnostic_command_states(Commands)]),
            halt(1)
    end.

nullable_revision(Revision) when is_list(Revision) ->
    list_to_binary(Revision);
nullable_revision(_) ->
    null.

diagnostic_command_states(Commands) ->
    maps:with([compile, eunit, common_test, coverage, preflight], Commands).

reason_text(candidate_revision_mismatch) -> <<"candidate_revision_mismatch">>;
reason_text(candidate_checkout_not_clean) -> <<"candidate_checkout_not_clean">>;
reason_text(candidate_inputs_changed) -> <<"candidate_inputs_changed">>;
reason_text(cannot_verify_candidate) -> <<"cannot_verify_candidate">>;
reason_text(release_version_metadata_mismatch) -> <<"release_version_metadata_mismatch">>;
reason_text(cannot_read_release_version_metadata) -> <<"cannot_read_release_version_metadata">>;
reason_text(otp_version_check_failed) -> <<"otp_version_check_failed">>;
reason_text(wrong_rebar3_version) -> <<"wrong_rebar3_version">>;
reason_text(rebar3_version_check_failed) -> <<"rebar3_version_check_failed">>;
reason_text(invalid_toolchain_pins) -> <<"invalid_toolchain_pins">>;
reason_text(cannot_read_toolchain_pins) -> <<"cannot_read_toolchain_pins">>;
reason_text(missing_escript) -> <<"missing_escript">>;
reason_text(missing_rebar3) -> <<"missing_rebar3">>;
reason_text(missing_git) -> <<"missing_git">>;
reason_text(rebar_base_dir_not_empty) -> <<"rebar_base_dir_not_empty">>;
reason_text(invalid_rebar_base_dir) -> <<"invalid_rebar_base_dir">>;
reason_text(cannot_read_rebar_base_dir) -> <<"cannot_read_rebar_base_dir">>;
reason_text(private_directory_not_empty) -> <<"private_directory_not_empty">>;
reason_text(private_path_exists) -> <<"private_path_exists">>;
reason_text(cannot_create_private_directory) -> <<"cannot_create_private_directory">>;
reason_text(invalid_ct_directories) -> <<"invalid_ct_directories">>;
reason_text(missing_ct_directories) -> <<"missing_ct_directories">>;
reason_text(cannot_read_rebar_config) -> <<"cannot_read_rebar_config">>;
reason_text(duplicate_suite_module) -> <<"duplicate_suite_module">>;
reason_text(duplicate_compiled_suite) -> <<"duplicate_compiled_suite">>;
reason_text(suite_source_beam_mismatch) -> <<"suite_source_beam_mismatch">>;
reason_text(suite_missing_all) -> <<"suite_missing_all">>;
reason_text(suite_declaration_failed) -> <<"suite_declaration_failed">>;
reason_text(suite_load_failed) -> <<"suite_load_failed">>;
reason_text(duplicate_group_name) -> <<"duplicate_group_name">>;
reason_text(malformed_group_declaration) -> <<"malformed_group_declaration">>;
reason_text(malformed_test_declaration) -> <<"malformed_test_declaration">>;
reason_text(unknown_test_case) -> <<"unknown_test_case">>;
reason_text(unknown_group_reference) -> <<"unknown_group_reference">>;
reason_text(cyclic_group_reference) -> <<"cyclic_group_reference">>;
reason_text(malformed_test_reference) -> <<"malformed_test_reference">>;
reason_text(missing_or_invalid_coverage_export) -> <<"missing_or_invalid_coverage_export">>;
reason_text(no_handwritten_modules) -> <<"no_handwritten_modules">>;
reason_text(cannot_start_cover) -> <<"cannot_start_cover">>;
reason_text(module_not_instrumented) -> <<"module_not_instrumented">>;
reason_text(cannot_import_coverage_export) -> <<"cannot_import_coverage_export">>;
reason_text(invalid_module_line_coverage) -> <<"invalid_module_line_coverage">>;
reason_text(missing_module_line_coverage) -> <<"missing_module_line_coverage">>;
reason_text(invalid_line_data) -> <<"invalid_line_data">>;
reason_text(incomplete_evidence) -> <<"incomplete_evidence">>;
reason_text(compile_command_failed) -> <<"compile_command_failed">>;
reason_text(test_profile_compile_failed) -> <<"test_profile_compile_failed">>;
reason_text(eunit_command_failed) -> <<"eunit_command_failed">>;
reason_text(common_test_command_failed) -> <<"common_test_command_failed">>;
reason_text(coverage_command_failed) -> <<"coverage_command_failed">>;
reason_text(invalid_interop_evidence) -> <<"invalid_interop_evidence">>;
reason_text(paths_must_be_absolute) -> <<"paths_must_be_absolute">>;
reason_text(invalid_revision) -> <<"invalid_revision">>;
reason_text(output_paths_must_be_distinct_and_outside_candidate) ->
    <<"output_paths_must_be_distinct_and_outside_candidate">>;
reason_text(build_and_evidence_paths_must_be_outside_candidate) ->
    <<"build_and_evidence_paths_must_be_outside_candidate">>;
reason_text(invalid_build_or_evidence_path) -> <<"invalid_build_or_evidence_path">>;
reason_text(evidence_path_must_be_outside_candidate) ->
    <<"evidence_path_must_be_outside_candidate">>;
reason_text(provisional_path_must_be_distinct_and_outside_candidate) ->
    <<"provisional_path_must_be_distinct_and_outside_candidate">>;
reason_text(missing_local_baseline_tag) -> <<"missing_local_baseline_tag">>;
reason_text(baseline_tag_mismatch) -> <<"baseline_tag_mismatch">>;
reason_text(invalid_provisional_report) -> <<"invalid_provisional_report">>;
reason_text(cannot_read_provisional_report) -> <<"cannot_read_provisional_report">>;
reason_text(Reason) when is_atom(Reason) -> atom_to_binary(Reason, utf8);
reason_text(_) -> <<"baseline_failure">>.

atomic_write_new(Path, Contents) ->
    case filelib:ensure_dir(Path) of
        ok ->
            Temp = Path ++ ".tmp-" ++ os:getpid(),
            case file:open(Temp, [write, exclusive, raw, binary]) of
                {ok, Io} ->
                    Result = case file:write(Io, Contents) of
                        ok -> file:sync(Io);
                        {error, _} = Error -> Error
                    end,
                    CloseResult = file:close(Io),
                    case {Result, CloseResult} of
                        {ok, ok} ->
                            case file:make_link(Temp, Path) of
                                ok ->
                                    _ = file:delete(Temp),
                                    ok;
                                {error, _} ->
                                    _ = file:delete(Temp),
                                    {error, cannot_publish_output}
                            end;
                        _ ->
                            _ = file:delete(Temp),
                            {error, cannot_write_output}
                    end;
                {error, _} ->
                    {error, cannot_create_temporary_output}
            end;
        {error, _} ->
            {error, cannot_create_output_directory}
    end.

utc_timestamp() ->
    list_to_binary(calendar:system_time_to_rfc3339(erlang:system_time(second), [
        {unit, second}, {offset, "Z"}
    ])).

run_process(Executable, Arguments, Cwd, Environment, Capture) ->
    try
        Port = open_port({spawn_executable, Executable}, [
            binary,
            exit_status,
            stderr_to_stdout,
            use_stdio,
            {args, Arguments},
            {cd, Cwd},
            {env, Environment}
        ]),
        collect_process(Port, Capture, <<>>)
    catch
        _:_ -> {error, cannot_start_command}
    end.

collect_process(Port, Capture, Output) ->
    receive
        {Port, {data, Data}} ->
            Next = case Capture of
                true when byte_size(Output) < 65536 ->
                    <<Output/binary, (binary:part(Data, 0, min(byte_size(Data),
                        65536 - byte_size(Output))))/binary>>;
                _ -> Output
            end,
            collect_process(Port, Capture, Next);
        {Port, {exit_status, Status}} ->
            {ok, Status, Output};
        {'EXIT', Port, _} ->
            {error, command_terminated}
    end.

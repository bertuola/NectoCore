#!/usr/bin/env escript
-mode(compile).
-include("../scripts/update_logic.hrl").

main(Args) ->
    try
        case Args of
            ["plan" | PlanArgs] ->
                plan_fixture(PlanArgs);
            [] ->
                check_and_propose();
            ["run"] ->
                check_and_propose();
            _ ->
                fail(2, "Usage: check_updates.escript [run | plan --fixture <json> [--proposals <json>]]")
        end
    catch
        throw:{update_error, Status, Message} ->
            io:format(standard_error, "Update check failed: ~ts~n", [Message]),
            halt(Status);
        Class:Reason:Stack ->
            io:format(
                standard_error,
                "Update check failed: internal error (~p:~p)~n",
                [Class, Reason]
            ),
            _ = Stack,
            halt(1)
    end.

plan_fixture(Args) ->
    Options = options(Args, #{}),
    FixturePath = required(fixture, Options),
    Fixture = decode_file(FixturePath),
    case maps:find(<<"error">>, Fixture) of
        {ok, Message} ->
            fail(1, "public metadata unavailable: ~ts", [Message]);
        error ->
            Proposals = case maps:find(proposals, Options) of
                {ok, Path} -> decode_file(Path);
                error -> []
            end,
            Updates = planned_updates(Fixture, Proposals),
            {Selected, Blocked} = update_logic_select_proposal(
                Updates, maps:get(<<"supplemental_packages">>, Fixture, [])
            ),
            io:format(
                "~ts~n",
                [json:encode(#{
                    <<"lock_policy">> => <<"exact">>,
                    <<"updates">> => [maps:get(<<"identity">>, U) || U <- Updates],
                    <<"selected">> => case Selected of
                        none -> null;
                        _ -> maps:get(<<"identity">>, Selected)
                    end,
                    <<"blocked">> => Blocked
                })]
            )
    end.

check_and_propose() ->
    require_main_clean_checkout(),
    Pins = read_pins(".tool-versions"),
    RebarLock = consult_lock("rebar.lock"),
    ToolingLock = consult_lock("config/tooling.lock"),
    ToolPins = locked_tool_packages(ToolingLock),
    PackagePins =
        case
            update_logic_merge_package_pins([
                locked_hex_packages(RebarLock),
                ToolPins
            ])
        of
            {ok, Pins0} -> Pins0;
            {error, Message} -> fail(1, Message)
        end,
    OtpLock = maps:get(otp_release, ToolingLock, #{}),
    case maps:get(version, OtpLock, undefined) of
        OtpVersion when is_list(OtpVersion) ->
            case list_to_binary(OtpVersion) =:= maps:get(<<"erlang">>, Pins) of
                true -> ok;
                false -> fail(1, ".tool-versions and config/tooling.lock OTP pins disagree", [])
            end;
        _ ->
            fail(1, ".tool-versions and config/tooling.lock OTP pins disagree", [])
    end,
    require_update_toolchain(Pins, ToolingLock),
    OtpReleases = otp_releases(),
    HexReleases = [{Name, hex_releases(Name)} || {Name, _} <- PackagePins],
    Fixture = #{
        <<"otp">> => #{
            <<"current">> => maps:get(<<"erlang">>, Pins),
            <<"releases">> => OtpReleases
        },
        <<"hex">> => [
            #{<<"name">> => Name, <<"current">> => Version, <<"releases">> => Releases}
         || {Name, Version} <- PackagePins,
            {Name0, Releases} <- HexReleases,
            Name =:= Name0
        ]
    },
    Existing = open_proposals(),
    Updates = planned_updates(Fixture, Existing),
    SupplementalNames = [Name || {Name, _} <- ToolPins],
    {Selected, Blocked} = update_logic_select_proposal(Updates, SupplementalNames),
    lists:foreach(
        fun(#{<<"reason">> := Reason}) ->
            io:format(standard_error, "Skipping blocked update: ~ts~n", [Reason])
        end,
        Blocked
    ),
    case {Selected, Blocked} of
        {none, []} ->
            io:format("No stable supported updates are available.~n");
        {none, _} ->
            fail(1, "available updates are blocked; no candidate has safe exact lock regeneration", []);
        {Update, _} ->
            propose(Update, SupplementalNames)
    end.

require_update_toolchain(Pins, ToolingLock) ->
    require_success(run_command(escript, ["scripts/check_otp.escript"]), "pinned OTP verification"),
    RebarLock = case maps:get(rebar, ToolingLock, undefined) of
        #{version := Version, sha256 := _, windows_launcher_sha256 := _} = Lock
                when is_list(Version) ->
            Lock;
        _ ->
            fail(1, "invalid rebar3 executable lock in config/tooling.lock", [])
    end,
    verify_rebar_executable(RebarLock),
    RebarVersion = list_to_binary(maps:get(version, RebarLock)),
    RuntimeVersion = case run_command(rebar3, ["--version"]) of
        {0, Output} -> Output;
        {Status, _} -> fail(1, "cannot inspect rebar3 version (exit status ~B)", [Status])
    end,
    case update_logic_check_rebar_version(
        maps:get(<<"rebar">>, Pins),
        RebarVersion,
        RuntimeVersion
    ) of
        ok -> ok;
        {error, Message} -> fail(1, Message)
    end.

verify_rebar_executable(RebarLock) ->
    Launcher = case os:find_executable("rebar3") of
        false -> fail(1, "required command is unavailable: rebar3", []);
        Path -> Path
    end,
    {Executable, ExpectedLauncherDigest} = case
        string:lowercase(filename:extension(Launcher))
    of
        ".cmd" ->
            {
                filename:rootname(Launcher),
                list_to_binary(maps:get(windows_launcher_sha256, RebarLock))
            };
        ".bat" ->
            fail(1, "unsupported rebar3 launcher: ~ts", [Launcher]);
        _ ->
            {Launcher, undefined}
    end,
    case ExpectedLauncherDigest of
        undefined -> ok;
        _ -> verify_executable_digest(Launcher, ExpectedLauncherDigest)
    end,
    verify_executable_digest(Executable, list_to_binary(maps:get(sha256, RebarLock))).

verify_executable_digest(Path, ExpectedDigest) ->
    {ok, Bytes} = read_file(Path),
    case update_logic_check_rebar_asset(ExpectedDigest, Bytes) of
        ok -> ok;
        {error, Message} -> fail(1, "~ts: ~ts", [Message, Path])
    end.

planned_updates(Fixture, Proposals) ->
    case update_logic_plan(Fixture, Proposals) of
        {ok, Updates} -> Updates;
        {error, Message} -> fail(1, Message)
    end.

options([], Acc) -> Acc;
options(["--fixture", Path | Rest], Acc) ->
    unique_option(fixture, Path, Rest, Acc);
options(["--proposals", Path | Rest], Acc) ->
    unique_option(proposals, Path, Rest, Acc);
options([Option | _], _) ->
    fail(2, "Unknown or incomplete option: ~ts", [Option]).

unique_option(Key, Value, Rest, Acc) ->
    case maps:is_key(Key, Acc) of
        true -> fail(2, "Duplicate option for ~p", [Key]);
        false -> options(Rest, Acc#{Key => Value})
    end.

required(Key, Options) ->
    case maps:find(Key, Options) of
        {ok, Value} -> Value;
        error -> fail(2, "Missing required option --~ts", [atom_to_list(Key)])
    end.

decode_file(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} ->
            try json:decode(Bytes) of
                Value -> Value
            catch
                _:_ -> fail(1, "invalid JSON metadata file: ~ts", [Path])
            end;
        {error, Reason} ->
            fail(1, "cannot read metadata file ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

read_pins(Path) ->
    {ok, Bytes} = read_file(Path),
    Lines = binary:split(Bytes, <<"\n">>, [global]),
    Pins = lists:foldl(
        fun(Line, Acc) ->
            case string:lexemes(string:trim(Line), " \t\r") of
                [Name, Version] when
                    Name =:= <<"erlang">>; Name =:= <<"rebar">>; Name =:= <<"elixir">>
                ->
                    case maps:is_key(Name, Acc) of
                        true -> fail(1, "duplicate exact toolchain pin in ~ts", [Path]);
                        false -> Acc#{Name => Version}
                    end;
                [] -> Acc;
                _ -> fail(1, "invalid exact toolchain pin in ~ts", [Path])
            end
        end,
        #{},
        Lines
    ),
    case lists:sort(maps:keys(Pins)) of
        [<<"elixir">>, <<"erlang">>, <<"rebar">>] -> Pins;
        _ -> fail(1, "toolchain pins must contain erlang, rebar, and elixir", [])
    end.

consult_lock(Path) ->
    case file:consult(Path) of
        {ok, [Lock]} -> Lock;
        {ok, _} -> fail(1, "unexpected lock format in ~ts", [Path]);
        {error, Reason} -> fail(1, "cannot read lock ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

locked_hex_packages(Lock) ->
    case rebar_lock_packages(Lock, []) of
        Packages -> lists:usort(Packages)
    end.

rebar_lock_packages([], Acc) -> Acc;
rebar_lock_packages([{_, {pkg, Name, Version}, _} | Rest], Acc)
        when is_binary(Name), is_binary(Version) ->
    rebar_lock_packages(Rest, [{Name, Version} | Acc]);
rebar_lock_packages([_ | Rest], Acc) ->
    rebar_lock_packages(Rest, Acc);
rebar_lock_packages(_, Acc) ->
    Acc.

locked_tool_packages(#{rebar := #{components := Components}} = Lock) when
    is_list(Components)
->
    case update_logic_tooling_pins(Lock) of
        {ok, Pins} -> Pins;
        {error, Message} -> fail(1, Message)
    end;
locked_tool_packages(_) ->
    fail(1, "invalid config/tooling.lock", []).

otp_releases() ->
    Data = fetch_json("https://api.github.com/repos/erlang/otp/releases?per_page=100"),
    case Data of
        Releases when is_list(Releases), Releases =/= [] ->
            [
                case Release of
                    #{<<"tag_name">> := Tag} -> Tag;
                    _ -> fail(1, "invalid OTP release metadata response", [])
                end
             || Release <- Releases
            ];
        _ ->
            fail(1, "empty or invalid OTP release metadata response", [])
    end.

hex_releases(Name) ->
    Url = <<"https://hex.pm/api/packages/", Name/binary, "/releases">>,
    Data = fetch_json(binary_to_list(Url)),
    case Data of
        Releases when is_list(Releases), Releases =/= [] ->
            lists:flatmap(
                fun
                    (#{<<"version">> := _} = Release) ->
                        case maps:get(<<"retirement">>, Release, null) of
                            null -> [Release];
                            _ -> []
                        end;
                    (_) ->
                        fail(1, "invalid Hex release metadata response", [])
                end,
                Releases
            );
        _ ->
            fail(1, "empty or invalid Hex release metadata response", [])
    end.

fetch_json(Url) ->
    Output = case run_command(curl, ["--fail", "--silent", "--show-error", "--location", Url]) of
        {0, Bytes} -> Bytes;
        {Status, _} -> fail(1, "public metadata request failed (curl exit status ~B)", [Status])
    end,
    try json:decode(Output)
    catch
        _:_ -> fail(1, "invalid public metadata response from ~ts", [Url])
    end.

open_proposals() ->
    Output = case run_command(gh, [
        "pr", "list", "--state", "open", "--json", "headRefName", "--limit", "1000"
    ]) of
        {0, Bytes} -> Bytes;
        {Status, _} ->
            fail(1, "cannot inspect open proposals (gh exit status ~B)", [Status])
    end,
    try
        [maps:get(<<"headRefName">>, P) || P <- json:decode(Output), is_map(P)]
    catch
        _:_ -> fail(1, "cannot interpret open pull request metadata", [])
    end.

propose(Update, SupplementalNames) ->
    case update_logic_proposal_readiness(Update, SupplementalNames) of
        ok -> ok;
        {error, Reason} -> fail(1, Reason)
    end,
    Name = maps:get(name, Update),
    Version = maps:get(version, Update),
    Identity = maps:get(<<"identity">>, Update),
    Branch = binary_to_list(Identity),
    require_success(run_command(git, ["switch", "--create", Branch, "main"]), "create update branch"),
    update_hex_lock(Name),
    require_success(run_command(rebar3, ["compile"]), "default dependency resolution"),
    require_success(run_command(rebar3, ["as", "test", "compile"]), "test dependency resolution"),
    require_success(run_command(escript, ["scripts/dependencies.escript", "check", "--profile", "default"]),
        "default dependency inventory resolution"),
    require_success(run_command(escript, ["scripts/dependencies.escript", "check", "--profile", "test"]),
        "test dependency inventory resolution"),
    require_success(run_command(git, ["add", ".tool-versions", "rebar.lock", "config/tooling.lock"]),
        "stage exact update locks"),
    require_success(run_command(git, ["commit", "--message", "chore: propose " ++ binary_to_list(Identity)]),
        "commit update proposal"),
    require_success(run_command(git, ["push", "--set-upstream", "origin", Branch]), "push update branch"),
    Title = "chore: update " ++ binary_to_list(Name) ++ " to " ++ binary_to_list(Version),
    Body = "Automated update proposal for `" ++ binary_to_list(Identity) ++ "`.\n\n"
        ++ "The exact committed locks and dependency inventory are included. Review and merge manually; "
        ++ "the workflow does not merge or write to the protected branch.",
    require_success(
        run_command(gh, ["pr", "create", "--base", "main", "--head", Branch, "--title", Title, "--body", Body]),
        "create update pull request"
    ),
    io:format("Opened reviewed update proposal ~ts~n", [Identity]).

require_main_clean_checkout() ->
    case run_command(git, ["branch", "--show-current"]) of
        {0, Branch} ->
            case string:trim(Branch) of
                "main" -> ok;
                _ -> fail(1, "update proposals must start from the protected main branch", [])
            end;
        {BranchStatus, _} ->
            fail(1, "cannot inspect current branch (git exit status ~B)", [BranchStatus])
    end,
    case run_command(git, ["status", "--porcelain"]) of
        {0, <<>>} -> ok;
        {0, _} -> fail(1, "update proposals require a clean checkout", []);
        {StatusStatus, _} ->
            fail(1, "cannot inspect checkout status (git exit status ~B)", [StatusStatus])
    end.

update_hex_lock(Name) ->
    require_success(
        run_command(rebar3, ["upgrade", binary_to_list(Name)]),
        "rebar3 upgrade exact lock regeneration"
    ).

require_success({0, _}, _) -> ok;
require_success({Status, _}, Context) ->
    fail(1, "~ts failed (exit status ~B)", [Context, Status]).

run_command(Name, Args) ->
    Exe = case os:find_executable(atom_to_list(Name)) of
        false -> fail(1, "required command is unavailable: ~p", [Name]);
        Path -> Path
    end,
    Port = open_port({spawn_executable, Exe}, [
        binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}
    ]),
    collect(Port, <<>>, erlang:monotonic_time(millisecond) + 600000).

collect(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} -> collect(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} -> {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        fail(1, "external command timed out", [])
    end.

read_file(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} -> {ok, Bytes};
        {error, Reason} -> fail(1, "cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

fail(Status, Format, Args) ->
    throw({update_error, Status, iolist_to_binary(io_lib:format(Format, Args))}).

fail(Status, Message) when is_binary(Message) ->
    throw({update_error, Status, Message});
fail(Status, Message) when is_list(Message) ->
    throw({update_error, Status, list_to_binary(Message)}).

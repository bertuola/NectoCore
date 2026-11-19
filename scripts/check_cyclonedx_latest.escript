#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    try
        Latest =
            case Args of
                [] ->
                    #{
                        cli_version => latest_release("CycloneDX/cyclonedx-cli"),
                        spec_release => latest_release("CycloneDX/specification")
                    };
                ["--fixture", Path] ->
                    fixture_versions(Path);
                _ ->
                    fail(2, "Usage: check_cyclonedx_latest.escript [--fixture <json>]", [])
            end,
        check_versions(Latest)
    catch
        throw:{cyclonedx_update_error, Status, Message} ->
            io:format(standard_error, "CycloneDX latest check failed: ~ts~n", [Message]),
            halt(Status)
    end.

fixture_versions(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} ->
            try json:decode(Bytes) of
                #{
                    <<"cli_version">> := Cli,
                    <<"spec_release">> := Spec
                } ->
                    #{cli_version => normalize_tag(Cli), spec_release => normalize_tag(Spec)};
                _ ->
                    fail(2, "Invalid CycloneDX latest-check fixture: ~ts", [Path])
            catch
                _:_ -> fail(2, "Invalid CycloneDX latest-check fixture: ~ts", [Path])
            end;
        {error, Reason} ->
            fail(2, "Cannot read latest-check fixture ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

latest_release(Repository) ->
    Url = "https://api.github.com/repos/" ++ Repository ++ "/releases/latest",
    Curl =
        case os:find_executable("curl") of
            false -> fail(2, "Required command is unavailable: curl", []);
            Path -> Path
        end,
    Port = open_port({spawn_executable, Curl}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [
            "--fail",
            "--silent",
            "--show-error",
            "--location",
            "--retry",
            "3",
            "--max-time",
            "30",
            "--header",
            "Accept: application/vnd.github+json",
            "--header",
            "User-Agent: OpenDSC-CycloneDX-latest-check",
            Url
        ]}
    ]),
    Bytes =
        case collect(Port, <<>>, erlang:monotonic_time(millisecond) + 60000) of
            {0, Output} ->
                Output;
            {Status, _} ->
                fail(2, "GitHub release query failed for ~ts (curl exit ~B)", [Repository, Status])
        end,
    try json:decode(Bytes) of
        #{<<"tag_name">> := Tag} -> normalize_tag(Tag);
        _ -> fail(2, "Invalid GitHub release metadata for ~ts", [Repository])
    catch
        _:_ -> fail(2, "Invalid GitHub release metadata for ~ts", [Repository])
    end.

collect(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        fail(2, "GitHub release query timed out", [])
    end.

normalize_tag(<<"v", Version/binary>>) -> valid_version(Version);
normalize_tag(Version) -> valid_version(Version).

valid_version(Version) when is_binary(Version) ->
    case re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+$", [{capture, none}]) of
        match -> Version;
        nomatch -> fail(2, "Invalid CycloneDX release version: ~tp", [Version])
    end;
valid_version(Version) ->
    fail(2, "Invalid CycloneDX release version: ~tp", [Version]).

check_versions(#{cli_version := LatestCli, spec_release := LatestSpec}) ->
    Lock =
        case file:consult("config/tooling.lock") of
            {ok, [Value]} when is_map(Value) -> Value;
            _ -> fail(2, "Cannot read config/tooling.lock", [])
        end,
    Validator = maps:get(validator, Lock, #{}),
    Specification = maps:get(cyclonedx_specification, Lock, #{}),
    ensure(
        is_map(Validator) andalso is_map(Specification),
        "CycloneDX validator or specification lock is invalid",
        []
    ),
    CurrentCli = normalize_tag(text(maps:get(version, Validator, undefined))),
    CurrentSpec = normalize_tag(text(maps:get(release, Specification, undefined))),
    BomVersion = maps:get(bom_version, Specification, undefined),
    ValidatorInput = maps:get(validator_input, Specification, undefined),
    ensure(
        is_list(BomVersion) andalso is_list(ValidatorInput),
        "CycloneDX BOM version and validator input are missing",
        []
    ),
    ExpectedInput = lists:flatten("v" ++ string:replace(BomVersion, ".", "_", all)),
    ensure(
        map_size(Specification) =:= 3 andalso
            re:run(BomVersion, "^[0-9]+\\.[0-9]+$", [{capture, none}]) =:= match andalso
            ValidatorInput =:= ExpectedInput,
        "CycloneDX BOM version and validator input are inconsistent",
        []
    ),
    StaleCli = CurrentCli =/= LatestCli,
    StaleSpec = CurrentSpec =/= LatestSpec,
    case {StaleCli, StaleSpec} of
        {false, false} ->
            io:format(
                "CycloneDX CLI ~ts and specification release ~ts (BOM schema ~ts, validator input ~ts) match upstream latest.~n",
                [CurrentCli, CurrentSpec, BomVersion, ValidatorInput]
            );
        _ ->
            print_stale("CycloneDX CLI", CurrentCli, LatestCli, StaleCli),
            print_stale("CycloneDX specification", CurrentSpec, LatestSpec, StaleSpec),
            halt(1)
    end.

print_stale(_, _, _, false) ->
    ok;
print_stale(Name, Current, Latest, true) ->
    io:format(
        standard_error,
        "~ts pin is stale: locked ~ts, upstream latest ~ts. Review and update the exact lock and schema integration.~n",
        [Name, Current, Latest]
    ).

text(Value) when is_list(Value) -> list_to_binary(Value);
text(Value) -> Value.

ensure(true, _, _) -> ok;
ensure(false, Format, Args) -> fail(2, Format, Args).

fail(Status, Format, Args) ->
    throw({cyclonedx_update_error, Status, iolist_to_binary(io_lib:format(Format, Args))}).

#!/usr/bin/env escript
-mode(compile).
-include("../scripts/update_logic.hrl").

main(Args) ->
    try
        case Args of
            ["plan" | PlanArgs] ->
                plan_fixture(PlanArgs);
            ["compare-boms", First, Second] ->
                compare_candidate_boms(First, Second);
            ["otp-releases"] ->
                otp_release_discovery(upstream);
            ["otp-releases", "--fixture", Path] ->
                otp_release_discovery({fixture, Path});
            ["hex-releases"] ->
                hex_release_discovery(upstream, false, false);
            ["hex-releases", "--verify-archives"] ->
                hex_release_discovery(upstream, true, false);
            ["hex-releases", "--fixture", Path] ->
                hex_release_discovery({fixture, Path}, false, false);
            ["hex-releases", "--include-management"] ->
                hex_release_discovery(upstream, false, true);
            ["hex-releases", "--include-management", "--verify-archives"] ->
                hex_release_discovery(upstream, true, true);
            ["hex-releases", "--include-management", "--fixture", Path] ->
                hex_release_discovery({fixture, Path}, false, true);
            ["ubuntu-releases"] ->
                ubuntu_releases(upstream);
            ["ubuntu-releases", "--fixture", Path] ->
                ubuntu_releases({fixture, Path});
            ["ubuntu-packages"] ->
                ubuntu_packages({upstream, <<"metadata-only">>}, stdout);
            ["ubuntu-packages", "--verify-archives"] ->
                ubuntu_packages({upstream, <<"archive-verified">>}, stdout);
            ["ubuntu-packages", "--reconcile"] ->
                ubuntu_packages(reconcile, stdout);
            ["ubuntu-packages", "--reconcile", "--output", Output] ->
                ubuntu_packages(reconcile, {file, Output});
            ["ubuntu-packages", "--fixture", Path] ->
                ubuntu_packages({fixture, Path}, stdout);
            ["ubuntu-packages", "--fixture", Path, "--output", Output] ->
                ubuntu_packages({fixture, Path}, {file, Output});
            [] ->
                check_and_propose();
            ["run"] ->
                check_and_propose();
            _ ->
                fail(2, "Usage: check_updates.escript [run | plan --fixture <json> [--proposals <json>] | compare-boms <first> <second> | otp-releases [--fixture <file>] | hex-releases [--include-management] [--verify-archives | --fixture <file>] | ubuntu-releases [--fixture <file>] | ubuntu-packages [--verify-archives | --reconcile [--output <file>] | --fixture <file> [--output <file>]]]")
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

compare_candidate_boms(First, Second) ->
    {ok, FirstBytes} = read_file(First),
    {ok, SecondBytes} = read_file(Second),
    FirstBom = decode_candidate_bom(FirstBytes),
    SecondBom = decode_candidate_bom(SecondBytes),
    case update_logic_candidate_boms_reconcile(FirstBom, SecondBom) of
        ok -> ok;
        {error, Error} -> fail(1, Error)
    end,
    case {read_file(First), read_file(Second)} of
        {{ok, FirstBytes}, {ok, SecondBytes}} -> ok;
        _ -> fail(1, "candidate BOM changed during comparison", [])
    end,
    io:format("~ts~n", [json:encode(#{
        <<"status">> => <<"comparison-only">>,
        <<"first_sha256">> => sha256_hex(FirstBytes),
        <<"second_sha256">> => sha256_hex(SecondBytes),
        <<"components">> => length(maps:get(<<"components">>, FirstBom))
    })]).

decode_candidate_bom(Bytes) ->
    decode_strict_json(Bytes, "candidate BOM").

decode_strict_json(Bytes, Context) ->
    try
        {Value, ok, Rest} = json:decode(Bytes, ok, #{
            object_finish => fun(Pairs, Acc) ->
                Map = maps:from_list(Pairs),
                case map_size(Map) =:= length(Pairs) of
                    true -> {Map, Acc};
                    false -> fail(1, "duplicate ~ts JSON keys", [Context])
                end
            end
        }),
        case string:trim(Rest, both, " \t\r\n") of
            <<>> -> Value;
            _ -> fail(1, "trailing ~ts JSON", [Context])
        end
    catch
        error:_ -> fail(1, "invalid ~ts JSON", [Context])
    end.

hex_release_discovery(Source, VerifyArchives, IncludeManagement) ->
    {ok, RebarBytes} = read_file("rebar.lock"),
    {ok, LockBytes} = read_file("config/tooling.lock"),
    Rebar = read_rebar_pins("rebar.lock"),
    Lock = case update_logic_lock_snapshot(LockBytes) of
        {ok, Snapshot} -> Snapshot;
        {error, Error} -> fail(1, Error)
    end,
    Tooling = locked_tool_packages(Lock),
    {ManagementPins, ManagementEvidence, ManagementInputs} =
        management_hex_pins(IncludeManagement, LockBytes),
    Pins = case update_logic_merge_package_pins([
        [{maps:get(package, P), maps:get(version, P)} || P <- Rebar], Tooling, ManagementPins
    ]) of
        {ok, Values} when Values =/= [] -> Values;
        {ok, []} -> fail(1, "no locked Hex packages to observe", []);
        {error, Message} -> fail(1, Message)
    end,
    {Input, SourceName} = case Source of
        upstream -> {upstream, <<"https://hex.pm/api/packages">>};
        {fixture, Path} ->
            {ok, Bytes} = read_file(Path),
            Fixture = decode_strict_json(Bytes, "Hex fixture"),
            case is_map(Fixture) andalso
                lists:sort(maps:keys(Fixture)) =:= lists:sort([N || {N, _} <- Pins])
            of
                true -> {{fixture, Fixture}, <<"fixture">>};
                false -> fail(1, "incomplete Hex package metadata", [])
            end
    end,
    Packages = [hex_archive_evidence(hex_candidate(Name, Current, Input), VerifyArchives)
        || {Name, Current} <- Pins],
    case {read_file("rebar.lock"), read_file("config/tooling.lock")} of
        {{ok, RebarBytes}, {ok, LockBytes}} -> ok;
        _ -> fail(1, "dependency locks changed during Hex release discovery", [])
    end,
    case [{Path, read_file(Path)} || {Path, _} <- ManagementInputs] of
        ManagementInputs -> ok;
        _ -> fail(1, "management inputs changed during Hex release discovery", [])
    end,
    io:format("~ts~n", [json:encode(maps:merge(#{
        <<"source">> => SourceName,
        <<"status">> => <<"observational-only">>,
        <<"coverage">> => case IncludeManagement of
            true -> <<"rebar-supplemental-and-management">>;
            false -> <<"rebar-and-supplemental-only">>
        end,
        <<"rebar_lock_sha256">> => sha256_hex(RebarBytes),
        <<"tooling_lock_sha256">> => sha256_hex(LockBytes),
        <<"packages">> => Packages
    }, ManagementEvidence))]).

management_hex_pins(false, _) ->
    {[], #{}, []};
management_hex_pins(true, LockBytes) ->
    Paths = ["management/mix.lock", "management/mix.exs"],
    Inputs = [{Path, read_file(Path)} || Path <- Paths],
    Result = case run_command(escript, ["scripts/dependencies.escript", "management-pins"]) of
        {0, Output} -> decode_strict_json(string:trim(Output), "management inventory");
        {Status, Output} ->
            fail(1, "management inventory reconciliation failed (exit ~B): ~ts", [Status, Output])
    end,
    [{_, {ok, MixLock}}, {_, {ok, MixProject}}] = Inputs,
    case Result of
        #{
            <<"packages">> := Rows,
            <<"tooling_lock_sha256">> := LockHash,
            <<"mix_lock_sha256">> := MixHash,
            <<"mix_exs_sha256">> := ProjectHash
        } when is_list(Rows) ->
            case {LockHash, MixHash, ProjectHash} =:=
                {sha256_hex(LockBytes), sha256_hex(MixLock), sha256_hex(MixProject)}
            of
                true ->
                    {[{maps:get(<<"package">>, Row), maps:get(<<"version">>, Row)} || Row <- Rows],
                        #{<<"mix_lock_sha256">> => MixHash, <<"mix_exs_sha256">> => ProjectHash},
                        Inputs};
                false -> fail(1, "management inventory inputs changed during reconciliation", [])
            end;
        _ -> fail(1, "invalid management inventory", [])
    end.

hex_archive_evidence(#{<<"candidate">> := null} = Package, _) ->
    Package#{<<"archive_verification">> => <<"not-applicable">>};
hex_archive_evidence(Package, false) ->
    Package#{<<"archive_verification">> => <<"metadata-only">>};
hex_archive_evidence(#{
    <<"name">> := Name, <<"candidate">> := Version, <<"candidate_sha256">> := Expected
} = Package, true) ->
    Url = "https://repo.hex.pm/tarballs/" ++ binary_to_list(Name) ++ "-" ++
        binary_to_list(Version) ++ ".tar",
    Exe = case os:find_executable("curl") of
        false -> fail(1, "required command is unavailable: curl", []);
        Path -> Path
    end,
    Port = open_port({spawn_executable, Exe}, [
        binary, exit_status, stderr_to_stdout, use_stdio, {args, [
        "--disable", "--fail", "--silent", "--show-error", "--location",
        "--proto", "=https", "--proto-redir", "=https",
        "--max-time", "60", "--max-filesize", "67108864", Url
    ]}]),
    Digest = hex_archive_digest(Port, crypto:hash_init(sha256), 0,
        erlang:monotonic_time(millisecond) + 65000),
    case Digest of
        Expected -> Package#{<<"archive_verification">> => <<"archive-verified">>};
        _ -> fail(1, "Hex archive digest mismatch for ~ts", [Name])
    end.

hex_archive_digest(Port, Context, Size, Deadline) ->
    receive
        {Port, {data, Data}} when Size + byte_size(Data) =< 67108864 ->
            hex_archive_digest(Port, crypto:hash_update(Context, Data), Size + byte_size(Data), Deadline);
        {Port, {data, _}} ->
            port_close(Port),
            fail(1, "Hex archive exceeds the download size limit", []);
        {Port, {exit_status, 0}} ->
            string:lowercase(binary:encode_hex(crypto:hash_final(Context)));
        {Port, {exit_status, Status}} ->
            fail(1, "Hex archive request failed (curl exit status ~B)", [Status])
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        fail(1, "Hex archive request timed out", [])
    end.

hex_candidate(Name, Current, Input) ->
    {Package, Digest, Details} = case Input of
        upstream ->
            {Metadata, Hash} = hex_fetch("https://hex.pm/api/packages/" ++ binary_to_list(Name)),
            {Metadata, Hash, upstream};
        {fixture, Fixture} ->
            case maps:get(Name, Fixture) of
                #{<<"package">> := Metadata, <<"details">> := FixtureDetails} when is_map(FixtureDetails) ->
                    {Metadata, null, FixtureDetails};
                _ -> fail(1, "invalid Hex fixture package metadata", [])
            end
    end,
    Versions = case Package of
        #{<<"name">> := Name, <<"releases">> := Releases}
                when is_list(Releases), Releases =/= [], length(Releases) =< 5000 ->
            case lists:all(fun
                (#{<<"version">> := V}) -> update_logic_hex_version(V);
                (_) -> false
            end, Releases) of
                true -> [maps:get(<<"version">>, R) || R <- Releases];
                false -> fail(1, "invalid Hex release metadata", [])
            end;
        _ -> fail(1, "invalid Hex package metadata", [])
    end,
    case lists:member(Current, Versions) andalso length(Versions) =:= length(lists:usort(Versions)) of
        true -> ok;
        false -> fail(1, "incomplete or duplicate Hex release metadata", [])
    end,
    {ok, {Major, _, _} = CurrentParts} = update_logic_version_tuple(Current),
    Newer = lists:reverse(lists:sort([
        {Parts, Version}
     || Version <- Versions,
        {ok, Parts} <- [update_logic_version_tuple(Version)],
        element(1, Parts) =:= Major, Parts > CurrentParts
    ])),
    {Candidate, Checksum, DetailDigests} = hex_candidate_details(Name, Newer, Details, []),
    #{
        <<"name">> => Name, <<"current">> => Current,
        <<"candidate">> => Candidate, <<"candidate_sha256">> => Checksum,
        <<"package_metadata_sha256">> => Digest, <<"release_metadata_sha256">> => DetailDigests
    }.

hex_candidate_details(_, [], _, Digests) ->
    {null, null, lists:reverse(Digests)};
hex_candidate_details(Name, [{_, Version} | Rest], Details, Digests) ->
    {Detail, Digest} = case Details of
        upstream ->
            hex_fetch("https://hex.pm/api/packages/" ++ binary_to_list(Name) ++
                "/releases/" ++ binary_to_list(Version));
        Fixture ->
            case maps:find(Version, Fixture) of
                {ok, Value} -> {Value, null};
                error -> fail(1, "missing Hex release detail", [])
            end
    end,
    case Detail of
        #{<<"version">> := Version, <<"retirement">> := Retirement, <<"checksum">> := Checksum}
                when is_binary(Checksum) ->
            case re:run(Checksum, <<"^[0-9a-f]{64}$">>, [{capture, none}]) of
                match -> ok;
                nomatch -> fail(1, "invalid Hex release checksum", [])
            end,
            case Retirement of
                null -> {Version, Checksum, lists:reverse([Digest | Digests])};
                #{<<"reason">> := Reason} = Retired ->
                    ValidReason = lists:member(Reason, [
                        <<"other">>, <<"invalid">>, <<"security">>, <<"deprecated">>, <<"renamed">>
                    ]),
                    Message = maps:get(<<"message">>, Retired, null),
                    case ValidReason andalso (Message =:= null orelse is_binary(Message)) of
                        true -> hex_candidate_details(Name, Rest, Details, [Digest | Digests]);
                        false -> fail(1, "invalid Hex retirement metadata", [])
                    end;
                _ -> fail(1, "invalid Hex retirement metadata", [])
            end;
        _ -> fail(1, "invalid Hex release detail", [])
    end.

hex_fetch(Url) ->
    Bytes = case run_command(curl, [
        "--disable", "--fail", "--silent", "--show-error", "--location",
        "--proto", "=https", "--proto-redir", "=https",
        "--max-time", "30", "--max-filesize", "8388608", Url
    ]) of
        {0, Data} -> Data;
        {Status, _} -> fail(1, "Hex metadata request failed (curl exit status ~B)", [Status])
    end,
    {decode_strict_json(Bytes, "Hex metadata"), sha256_hex(Bytes)}.

otp_release_discovery(Source) ->
    {ok, ToolBytes} = read_file(".tool-versions"),
    {ok, LockBytes} = read_file("config/tooling.lock"),
    Pins = parse_pins(ToolBytes, ".tool-versions"),
    Lock = case update_logic_lock_snapshot(LockBytes) of
        {ok, Snapshot} -> Snapshot;
        {error, Error} -> fail(1, Error)
    end,
    Current = maps:get(<<"erlang">>, Pins),
    case Lock of
        #{otp_release := #{version := Version}} ->
            case update_logic_ascii_binary(Version) of
                {ok, Current} -> ok;
                _ -> fail(1, ".tool-versions and config/tooling.lock OTP pins disagree", [])
            end;
        _ -> fail(1, ".tool-versions and config/tooling.lock OTP pins disagree", [])
    end,
    Url = "https://api.github.com/repos/erlang/otp/releases",
    {Pages, Digests, SourceName} = case Source of
        upstream ->
            {Fetched, Hashes} = otp_metadata_pages(Url, 1, [], []),
            {Fetched, Hashes, list_to_binary(Url)};
        {fixture, Path} ->
            {ok, Bytes} = read_file(Path),
            {decode_otp_metadata(Bytes), [sha256_hex(Bytes)], <<"fixture">>}
    end,
    Candidate = case update_logic_otp_observations(Current, Pages) of
        {ok, none} -> null;
        {ok, Value} -> Value;
        {error, Message} -> fail(1, Message)
    end,
    case {read_file(".tool-versions"), read_file("config/tooling.lock")} of
        {{ok, ToolBytes}, {ok, LockBytes}} -> ok;
        _ -> fail(1, "toolchain pins changed during OTP release discovery", [])
    end,
    io:format("~ts~n", [json:encode(#{
        <<"source">> => SourceName,
        <<"status">> => <<"observational-only">>,
        <<"current">> => Current,
        <<"candidate">> => Candidate,
        <<"tool_versions_sha256">> => sha256_hex(ToolBytes),
        <<"tooling_lock_sha256">> => sha256_hex(LockBytes),
        <<"metadata_sha256">> => Digests
    })]).

otp_metadata_pages(Url, Page, Pages, Digests) ->
    PageUrl = Url ++ "?per_page=100&page=" ++ integer_to_list(Page),
    Bytes = case run_command(curl, [
        "--disable", "--fail", "--silent", "--show-error", "--location",
        "--proto", "=https", "--proto-redir", "=https",
        "--max-time", "30", "--max-filesize", "8388608", PageUrl
    ]) of
        {0, Data} -> Data;
        {Status, _} -> fail(1, "OTP release metadata request failed (curl exit status ~B)", [Status])
    end,
    Items = decode_otp_metadata(Bytes),
    case is_list(Items) andalso length(Items) =< 100 of
        false -> fail(1, "invalid OTP release metadata page", []);
        true when length(Items) < 100 ->
            {lists:reverse([Items | Pages]), lists:reverse([sha256_hex(Bytes) | Digests])};
        true when Page < 20 ->
            otp_metadata_pages(Url, Page + 1, [Items | Pages], [sha256_hex(Bytes) | Digests]);
        true ->
            fail(1, "OTP release metadata exceeds the pagination limit", [])
    end.

decode_otp_metadata(Bytes) ->
    decode_strict_json(Bytes, "OTP release metadata").

sha256_hex(Bytes) ->
    string:lowercase(binary:encode_hex(crypto:hash(sha256, Bytes))).

ubuntu_packages(Source, Destination) ->
    {ok, LockBytes} = read_file("config/tooling.lock"),
    Lock = case update_logic_lock_snapshot(LockBytes) of
        {ok, Snapshot} -> Snapshot;
        {error, LockError} -> fail(1, LockError)
    end,
    {Baseline, Architecture, Pins} = case update_logic_ubuntu_package_pins(Lock) of
        {ok, Release, Arch, Packages} -> {Release, Arch, Packages};
        {error, Message} -> fail(1, Message)
    end,
    {Output, SourceName, Evidence, Second, Runs} = case Source of
        {upstream, Mode} ->
            {Bytes, Image} = ubuntu_package_observations(Baseline, Architecture, Pins, Mode),
            {Bytes, Image, Mode, none, 1};
        reconcile ->
            {FirstOutput, Image} = ubuntu_package_observations(
                Baseline, Architecture, Pins, <<"archive-verified">>
            ),
            {SecondOutput, Image} = ubuntu_package_observations(
                Baseline, Architecture, Pins, <<"archive-verified">>
            ),
            {FirstOutput, Image, <<"archive-verified">>, SecondOutput, 2};
        {fixture, Path} ->
            {ok, Bytes} = read_file(Path),
            {Bytes, <<"fixture">>, <<"metadata-only">>, none, 1}
    end,
    Result = case Second of
        none -> update_logic_ubuntu_package_candidates(Pins, Output, Evidence);
        _ -> update_logic_ubuntu_reconcile(Pins, Output, Second)
    end,
    case Result of
        {ok, Candidates} ->
            case read_file("config/tooling.lock") of
                {ok, LockBytes} -> ok;
                {ok, _} -> fail(1, "tooling lock changed during Ubuntu package discovery", [])
            end,
            Report = json:encode(#{
                <<"source">> => SourceName,
                <<"baseline">> => Baseline,
                <<"architecture">> => Architecture,
                <<"status">> => <<"observational-only">>,
                <<"independent_runs">> => Runs,
                <<"tooling_lock_sha256">> =>
                    string:lowercase(binary:encode_hex(crypto:hash(sha256, LockBytes))),
                <<"observations">> => [
                    #{
                        <<"raw">> => Raw,
                        <<"sha256">> =>
                            string:lowercase(binary:encode_hex(crypto:hash(sha256, Raw)))
                    }
                 || Raw <- case Second of none -> [Output]; _ -> [Output, Second] end
                ],
                <<"packages">> => Candidates
            }),
            write_observation(Destination, [Report, $\n]);
        {error, Message2} -> fail(1, Message2)
    end.

write_observation(stdout, Bytes) ->
    io:put_chars(Bytes);
write_observation({file, Path}, Bytes) when is_list(Path), Path =/= [] ->
    write_observation_file(Path, Bytes, 3),
    io:format("Observational package report written to ~ts~n", [Path]);
write_observation(_, _) ->
    fail(2, "invalid observation output path", []).

write_observation_file(Path, Bytes, Attempts) when Attempts > 0 ->
    Name = ".opendsc-update-" ++ os:getpid() ++ "-" ++
        binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase)) ++ ".tmp",
    Temp = filename:join(filename:dirname(Path), Name),
    case file:open(Temp, [write, binary, exclusive]) of
        {ok, File} ->
            try
                observation_file_step(file:write(File, Bytes), "write temporary observation"),
                observation_file_step(file:sync(File), "sync temporary observation"),
                observation_file_step(file:make_link(Temp, Path), "publish new observation")
            after
                Close = file:close(File),
                Remove = file:delete(Temp),
                case {Close, Remove} of
                    {ok, ok} -> ok;
                    _ -> fail(1, "cannot close or remove temporary observation (~p, ~p)", [
                        Close, Remove
                    ])
                end
            end;
        {error, eexist} ->
            write_observation_file(Path, Bytes, Attempts - 1);
        {error, Reason} ->
            fail(1, "cannot create temporary observation: ~ts", [file:format_error(Reason)])
    end;
write_observation_file(_, _, 0) ->
    fail(1, "cannot reserve a unique temporary observation", []).

observation_file_step(ok, _) ->
    ok;
observation_file_step({error, Reason}, Context) ->
    fail(1, "cannot ~ts: ~ts", [Context, file:format_error(Reason)]).

ubuntu_package_observations(<<"24.04">>, <<"amd64">>, Pins, Mode) ->
    Image = "docker.io/library/ubuntu@sha256:77eb101c607d6e3d4f5ad0c8a02c2136c689b98aba1f359e6502ba517e5c57ec",
    case run_command(podman, ["info", "--format", "{{.Host.Security.Rootless}}"]) of
        {0, Rootless} ->
            case string:trim(Rootless) of
                <<"true">> -> ok;
                _ -> fail(1, "Ubuntu package discovery requires rootless Podman", [])
            end;
        {Status0, _} -> fail(1, "cannot inspect Podman rootless status (exit status ~B)", [Status0])
    end,
    Script =
        "set -eu\n"
        ". /etc/os-release\n"
        "[ \"$ID\" = ubuntu ] && [ \"$VERSION_ID\" = \"$1\" ]\n"
        "[ \"$(dpkg --print-architecture)\" = \"$2\" ]\n"
        "arch=$2; mode=$3; shift 3\n"
        "apt-get update --error-on=any -qq\n"
        "parse_metadata() {\n"
        "  awk "
        "-v expected_name=\"$name\" -v expected_version=\"$candidate\" '\n"
        "    BEGIN { RS=\"\"; FS=\"\\n\" }\n"
        "    {\n"
        "      pkg=ver=source=hash=\"\"\n"
        "      for (i=1; i<=NF; i++) {\n"
        "        if ($i ~ /^Package: /) { if (pkg != \"\") bad=1; pkg=substr($i, 10) }\n"
        "        if ($i ~ /^Version: /) { if (ver != \"\") bad=1; ver=substr($i, 10) }\n"
        "        if ($i ~ /^Source: /) { if (source != \"\") bad=1; source=substr($i, 9) }\n"
        "        if ($i ~ /^SHA256: /) { if (hash != \"\") bad=1; hash=substr($i, 9) }\n"
        "      }\n"
        "      if (pkg != expected_name || ver != expected_version || hash == \"\") { bad=1; next }\n"
        "      src=pkg; srcver=ver\n"
        "      if (source != \"\") {\n"
        "        n=split(source, parts, \" \"); src=parts[1]\n"
        "        if (n == 2 && parts[2] ~ /^\\([^()]+\\)$/) "
        "srcver=substr(parts[2], 2, length(parts[2])-2)\n"
        "        else if (n != 1) { bad=1; next }\n"
        "      }\n"
        "      value=src \"\\t\" srcver \"\\t\" hash\n"
        "      if (count && value != found) bad=1\n"
        "      found=value; count++\n"
        "    }\n"
        "    END { if (bad || !count) exit 1; print found }'\n"
        "}\n"
        "if [ \"$mode\" = archive-verified ]; then\n"
        "  work=$(mktemp -d); chown _apt:root \"$work\"; chmod 700 \"$work\"\n"
        "fi\n"
        "while [ \"$#\" -gt 0 ]; do\n"
        "  name=$1; locked=$2; shift 2\n"
        "  policy=$(apt-cache policy \"$name\")\n"
        "  candidate=$(printf '%s\\n' \"$policy\" | awk "
        "'/^  Candidate:/ {print $2; n++} END {if (n != 1) exit 1}')\n"
        "  repository=$(apt-cache madison \"$name\")\n"
        "  printf '%s\\n' \"$repository\" | awk -F '|' "
        "'{gsub(/^[ ]+|[ ]+$/, \"\", $2); print $2}' | grep -Fx -- \"$candidate\" >/dev/null\n"
        "  metadata=$(apt-cache show \"$name=$candidate\")\n"
        "  details=$(printf '%s\\n' \"$metadata\" | parse_metadata)\n"
        "  if [ \"$mode\" = archive-verified ]; then\n"
        "    dir=\"$work/$name\"; mkdir \"$dir\"; chown _apt:root \"$dir\"; chmod 700 \"$dir\"\n"
        "    (cd \"$dir\" && apt-get download -qq -- \"$name=$candidate\")\n"
        "    archive=\n"
        "    for file in \"$dir\"/*.deb; do\n"
        "      [ -f \"$file\" ] && [ -z \"$archive\" ] || exit 1\n"
        "      archive=$file\n"
        "    done\n"
        "    [ -n \"$archive\" ]\n"
        "    actual=$(sha256sum \"$archive\"); actual=${actual%% *}\n"
        "    expected=$(printf '%s\\n' \"$details\" | cut -f3)\n"
        "    [ \"$actual\" = \"$expected\" ] || "
        "{ printf 'archive digest mismatch for %s\\n' \"$name\" >&2; exit 1; }\n"
        "    archive_metadata=$(dpkg-deb -f \"$archive\" Package Version Source Architecture)\n"
        "    printf '%s\\n' \"$archive_metadata\" | grep -Fx \"Architecture: $arch\" >/dev/null ||\n"
        "      printf '%s\\n' \"$archive_metadata\" | grep -Fx 'Architecture: all' >/dev/null\n"
        "    archive_details=$(printf '%s\\nSHA256: %s\\n' \"$archive_metadata\" \"$actual\" | parse_metadata)\n"
        "    [ \"$archive_details\" = \"$details\" ] || "
        "{ printf 'archive metadata mismatch for %s\\n' \"$name\" >&2; exit 1; }\n"
        "  fi\n"
        "  if dpkg --compare-versions \"$candidate\" gt \"$locked\"; then comparison=newer\n"
        "  elif dpkg --compare-versions \"$candidate\" eq \"$locked\"; then comparison=equal\n"
        "  elif dpkg --compare-versions \"$candidate\" lt \"$locked\"; then comparison=older\n"
        "  else exit 1; fi\n"
        "  printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$name\" \"$candidate\" \"$comparison\" \"$details\" \"$mode\"\n"
        "done\n",
    Arguments = lists:flatmap(fun({Name, Version, _, _}) ->
        [binary_to_list(Name), binary_to_list(Version)]
    end, Pins),
    Options = [
        "run", "--rm", "--pull=never", "--network=slirp4netns",
        "--cap-drop=ALL", "--cap-add=SETUID", "--cap-add=SETGID", "--cap-add=CHOWN",
        "--cap-add=DAC_OVERRIDE", "--cap-add=FOWNER", "--security-opt=no-new-privileges",
        Image, "sh", "-c", Script, "opendsc-discovery", "24.04", "amd64", binary_to_list(Mode)
    ],
    case run_command(podman, Options ++ Arguments) of
        {0, Output} -> {Output, list_to_binary(Image)};
        {Status, Output} ->
            fail(1, "isolated Ubuntu package discovery failed (exit status ~B): ~ts", [Status, Output])
    end;
ubuntu_package_observations(_, _, _, _) ->
    fail(1, "no pinned observational image for the locked Ubuntu baseline and architecture", []).

ubuntu_releases(Source) ->
    {ok, LockBytes} = read_file("config/tooling.lock"),
    Lock = case update_logic_lock_snapshot(LockBytes) of
        {ok, Snapshot} -> Snapshot;
        {error, Error} -> fail(1, Error)
    end,
    Baseline = case Lock of
        #{otp_release := #{native_system := #{distribution := "ubuntu", release := Release}}}
                when is_list(Release) ->
            list_to_binary(Release);
        _ ->
            fail(1, "Ubuntu release discovery requires a locked Ubuntu baseline", [])
    end,
    Url = "https://changelogs.ubuntu.com/meta-release",
    {Metadata, SourceName} = case Source of
        upstream ->
            Bytes = case run_command(curl, [
                "--disable", "--fail", "--silent", "--show-error", "--location",
                "--proto", "=https", "--proto-redir", "=https",
                "--max-time", "30", "--max-filesize", "1048576", Url
            ]) of
                {0, Output} -> Output;
                {Status, _} -> fail(1, "Ubuntu release metadata request failed (curl exit status ~B)", [
                    Status
                ])
            end,
            {Bytes, list_to_binary(Url)};
        {fixture, Path} ->
            {ok, Bytes} = read_file(Path),
            {Bytes, <<"fixture">>}
    end,
    case update_logic_ubuntu_releases(Baseline, Metadata) of
        {ok, Candidates} ->
            case read_file("config/tooling.lock") of
                {ok, LockBytes} -> ok;
                {ok, _} -> fail(1, "tooling lock changed during Ubuntu release discovery", [])
            end,
            io:format("~ts~n", [json:encode(#{
                <<"source">> => SourceName,
                <<"baseline">> => Baseline,
                <<"metadata_sha256">> => sha256_hex(Metadata),
                <<"tooling_lock_sha256">> => sha256_hex(LockBytes),
                <<"candidates">> => Candidates
            })]);
        {error, Message} ->
            fail(1, Message)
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
    require_strict_otp_mode(),
    require_isolated_publication(),
    require_main_clean_checkout(),
    Pins = read_pins(".tool-versions"),
    RebarPins = read_rebar_pins("rebar.lock"),
    ToolingLock = consult_lock("config/tooling.lock"),
    ToolPins = locked_tool_packages(ToolingLock),
    PackagePins =
        case
            update_logic_merge_package_pins([
                [{maps:get(package, P), maps:get(version, P)} || P <- RebarPins],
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
    HexReleases = [{Name, hex_releases(Name, Current)} || {Name, Current} <- PackagePins],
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
            propose(Update, SupplementalNames, RebarPins)
    end.

require_isolated_publication() ->
    fail(1, "update proposals disabled: isolated publication is not implemented", []).

require_strict_otp_mode() ->
    case os:getenv("OPENDSC_OTP_MODE") of
        false -> ok;
        "strict" -> ok;
        _ -> fail(1, "update proposals require strict OTP mode", [])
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
    parse_pins(Bytes, Path).

parse_pins(Bytes, Path) ->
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

read_rebar_pins(Path) ->
    case file:consult(Path) of
        {ok, Terms} ->
            case update_logic_rebar_pins(Terms) of
                {ok, Pins} -> Pins;
                {error, Message} -> fail(1, "~ts: ~ts", [Path, Message])
            end;
        {error, Reason} ->
            fail(1, "cannot read lock ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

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

hex_releases(Name, Current) ->
    case maps:get(<<"candidate">>, hex_candidate(Name, Current, upstream)) of
        null -> [Current];
        Version -> [Current, Version]
    end.

fetch_json(Url) ->
    Output = case run_command(curl, [
        "--disable", "--fail", "--silent", "--show-error", "--location",
        "--proto", "=https", "--proto-redir", "=https",
        "--max-time", "30", "--max-filesize", "8388608", Url
    ]) of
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
    Data = try json:decode(Output)
    catch
        error:_ -> fail(1, "cannot interpret open pull request metadata", [])
    end,
    case update_logic_open_proposals(Data) of
        {ok, Identities} -> Identities;
        {error, Message} -> fail(1, Message)
    end.

propose(Update, SupplementalNames, RebarPins) ->
    case update_logic_proposal_readiness(Update, SupplementalNames) of
        ok -> ok;
        {error, Reason} -> fail(1, Reason)
    end,
    Name = maps:get(name, Update),
    Version = maps:get(version, Update),
    Identity = maps:get(<<"identity">>, Update),
    ResolverName = case update_logic_rebar_app(Name, RebarPins) of
        {ok, App} -> App;
        {error, ResolverError} -> fail(1, ResolverError)
    end,
    Branch = binary_to_list(Identity),
    BaseDir =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            [] -> fail(1, "REBAR_BASE_DIR must not be empty", []);
            Value -> Value
        end,
    require_success(run_command(git, ["switch", "--create", Branch, "main"]), "create update branch"),
    update_hex_lock(ResolverName),
    require_rebar_candidate(Name, Version, RebarPins),
    require_success(run_command(rebar3, ["compile"]), "default dependency resolution"),
    require_success(run_command(rebar3, ["as", "test", "compile"]), "test dependency resolution"),
    require_success(run_command(rebar3, ["release"]), "candidate release assembly"),
    require_success(
        run_command(escript, [
            "scripts/dependencies.escript"
            | update_logic_inventory_args("default", BaseDir)
        ]),
        "default dependency inventory resolution"
    ),
    require_success(
        run_command(escript, [
            "scripts/dependencies.escript"
            | update_logic_inventory_args("test", BaseDir)
        ]),
        "test dependency inventory resolution"
    ),
    require_rebar_candidate(Name, Version, RebarPins),
    require_success(run_command(git, ["add", ".tool-versions", "rebar.lock", "config/tooling.lock"]),
        "stage exact update locks"),
    require_success(run_command(git, ["commit", "--message", "chore: propose " ++ binary_to_list(Identity)]),
        "commit update proposal"),
    Revision = candidate_revision(),
    require_candidate_clean(Revision),
    audit_candidate(BaseDir, Revision),
    require_candidate_clean(Revision),
    push_candidate(Revision, Branch),
    Title = "chore: update " ++ binary_to_list(Name) ++ " to " ++ binary_to_list(Version),
    Body = "Automated update proposal for `" ++ binary_to_list(Identity) ++ "`.\n\n"
        ++ "The exact committed locks and dependency inventory are included. Review and merge manually; "
        ++ "the workflow does not merge or write to the protected branch.\n\n"
        ++ "The generated commit has no DCO sign-off. A maintainer must review the contribution and add a "
        ++ "human DCO 1.1 sign-off to each commit before merging, then rerun required checks "
        ++ "for the resulting revision.",
    require_success(
        run_command(gh, ["pr", "create", "--base", "main", "--head", Branch, "--title", Title, "--body", Body]),
        "create update pull request"
    ),
    io:format("Opened reviewed update proposal ~ts~n", [Identity]).

push_candidate(Revision, Branch) ->
    RefSpec = binary_to_list(Revision) ++ ":refs/heads/" ++ Branch,
    require_success(run_command(git, ["push", "origin", RefSpec]), "push update branch").

require_rebar_candidate(Package, Proposed, Original) ->
    CandidatePins = read_rebar_pins("rebar.lock"),
    case update_logic_rebar_candidate(Package, Proposed, Original, CandidatePins) of
        ok -> ok;
        {error, CandidateError} -> fail(1, CandidateError)
    end.

candidate_revision() ->
    Revision = case run_command(git, ["rev-parse", "--verify", "HEAD"]) of
        {0, Output} -> string:trim(Output);
        {Status, _} -> fail(1, "cannot inspect candidate revision (git exit status ~B)", [Status])
    end,
    case re:run(Revision, <<"^([0-9a-f]{40}|[0-9a-f]{64})$">>, [{capture, none}]) of
        match -> Revision;
        nomatch -> fail(1, "invalid candidate revision", [])
    end.

require_candidate_clean(Revision) ->
    case candidate_revision() of
        Revision -> ok;
        _ -> fail(1, "candidate revision changed during validation", [])
    end,
    case run_command(git, ["status", "--porcelain"]) of
        {0, <<>>} -> ok;
        {0, _} -> fail(1, "candidate checkout changed during validation", []);
        {Status, _} -> fail(1, "cannot inspect candidate checkout (git exit status ~B)", [Status])
    end.

audit_candidate(BaseDir, Revision) ->
    Root = filename:join(BaseDir, "candidate-evidence"),
    case filelib:ensure_dir(filename:join(Root, "placeholder")) of
        ok -> ok;
        {error, RootError} ->
            fail(1, "cannot create candidate evidence root: ~ts", [file:format_error(RootError)])
    end,
    EvidenceDir = filename:join(Root, binary_to_list(Revision)),
    case file:make_dir(EvidenceDir) of
        ok -> ok;
        {error, DirError} ->
            fail(1, "cannot create fresh candidate evidence directory: ~ts", [
                file:format_error(DirError)
            ])
    end,
    Results = [
        audit_candidate_profile(Profile, BaseDir, EvidenceDir, Revision)
     || Profile <- ["default", "test"]
    ],
    case lists:all(fun(Result) -> Result =:= ok end, Results) of
        true -> ok;
        false -> fail(1, "candidate audit failed; proposal was not pushed", [])
    end.

audit_candidate_profile(Profile, BaseDir, EvidenceDir, Revision) ->
    ReportPath = filename:join(EvidenceDir, "audit-" ++ Profile ++ ".json"),
    BomPath = filename:join(EvidenceDir, "bom-" ++ Profile ++ ".json"),
    CommonArgs = [
        "scripts/dependencies.escript",
        "--profile",
        Profile,
        "--release-dir",
        filename:join([BaseDir, "default", "rel", "opendsc"])
    ],
    [Script | Options] = CommonArgs,
    {BomStatus, BomOutput} = run_command(escript, [
        Script,
        "sbom" | Options ++ ["--output", BomPath]
    ]),
    {Status, Output} = run_command(escript, [
        Script,
        "audit" | Options ++ ["--output", ReportPath]
    ]),
    Report = case file:read_file(ReportPath) of
        {ok, Bytes} ->
            try json:decode(Bytes)
            catch
                error:_ -> invalid
            end;
        {error, _} ->
            invalid
    end,
    Bom = case file:read_file(BomPath) of
        {ok, BomBytes} -> BomBytes;
        {error, _} -> invalid
    end,
    AuditResult = update_logic_candidate_audit_result(Status, Report, Revision),
    BomResult = update_logic_candidate_bom_result(BomStatus, Bom, Report),
    case {AuditResult, BomResult} of
        {ok, ok} ->
            io:format("Candidate ~ts audit clean; evidence: ~ts~n", [Profile, EvidenceDir]),
            ok;
        _ ->
            io:format(standard_error, "Candidate ~ts audit ~p (exit ~B): ~ts~n", [
                Profile, AuditResult, Status, Output
            ]),
            case BomResult of
                ok -> ok;
                _ -> io:format(standard_error, "Candidate ~ts BOM ~p (exit ~B): ~ts~n", [
                    Profile, BomResult, BomStatus, BomOutput
                ])
            end,
            {error, candidate_evidence}
    end.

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

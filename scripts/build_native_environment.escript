#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main(Args) ->
    try
        build(options(Args))
    catch
        throw:{native_builder_error, Message} ->
            io:format(standard_error, "Native builder error: ~ts~n", [Message]),
            halt(2)
    end.

options(Args) ->
    Options = options(Args, #{}),
    check(
        lists:sort(maps:keys(maps:remove(environment_timeout, Options))) =:=
            [base_image, ca_bundle, snapshot, work],
        "Expected --base-image, --snapshot, --ca-bundle and --work"
    ),
    Image = maps:get(base_image, Options),
    check(
        re:run(Image, "^docker\\.io/library/ubuntu@sha256:[0-9a-f]{64}$", [{capture, none}]) =:= match,
        "Base image must be an immutable official Ubuntu image digest"
    ),
    check(valid_snapshot(maps:get(snapshot, Options)), "Invalid Ubuntu snapshot timestamp"),
    Options#{environment_timeout => environment_timeout(Options)}.

options([], Acc) ->
    Acc;
options([Flag, Value | Rest], Acc) when Value =/= [] ->
    Key = case Flag of
        "--base-image" -> base_image;
        "--snapshot" -> snapshot;
        "--ca-bundle" -> ca_bundle;
        "--environment-timeout" -> environment_timeout;
        "--work" -> work;
        _ -> fail("Unknown option: ~ts", [Flag])
    end,
    check(not maps:is_key(Key, Acc), "Duplicate option"),
    options(Rest, Acc#{Key => Value});
options(_, _) ->
    fail("Invalid native builder arguments", []).

environment_timeout(Options) ->
    Value = maps:get(environment_timeout, Options, "1200"),
    check(
        re:run(Value, "^[1-9][0-9]{0,3}$", [{capture, none}]) =:= match andalso
            list_to_integer(Value) =< 7200,
        "Invalid environment timeout: expected 1 to 7200 seconds"
    ),
    list_to_integer(Value).

valid_snapshot(Value) ->
    case re:run(
        Value, "^([0-9]{4})([0-9]{2})([0-9]{2})T([0-9]{2})([0-9]{2})([0-9]{2})Z$",
        [{capture, all_but_first, list}]
    ) of
        {match, [Y, M, D, H, Min, S]} ->
            Year = list_to_integer(Y),
            Year > 0 andalso calendar:valid_date({Year, list_to_integer(M), list_to_integer(D)}) andalso
                list_to_integer(H) < 24 andalso list_to_integer(Min) < 60 andalso
                list_to_integer(S) < 60;
        nomatch ->
            false
    end.

build(Options) ->
    CaPath = filename:absname(maps:get(ca_bundle, Options)),
    Ca = read_regular(CaPath, 8388608),
    check(binary:match(Ca, <<"-----BEGIN CERTIFICATE-----">>) =/= nomatch, "Invalid CA bundle"),
    RecipePath = filename:join(filename:dirname(escript:script_name()), "native-builder.Containerfile"),
    Recipe = read_regular(RecipePath, 1048576),
    ArchiveScriptPath = filename:join(filename:dirname(escript:script_name()), "native-package-archives.sh"),
    ArchiveScript = read_regular(ArchiveScriptPath, 1048576),
    Podman = executable("podman"),
    Work = filename:absname(maps:get(work, Options)),
    file_ok(file:make_dir(Work), "create new work directory"),
    file_ok(file:change_mode(Work, 8#700), "restrict work directory"),
    file_ok(file:write_file(filename:join(Work, "bootstrap-ca.crt"), Ca, [exclusive]), "stage CA bundle"),
    file_ok(file:write_file(filename:join(Work, "Containerfile"), Recipe, [exclusive]), "stage builder recipe"),
    file_ok(
        file:write_file(filename:join(Work, "native-package-archives.sh"), ArchiveScript, [exclusive]),
        "stage archive reconciliation script"
    ),
    ImageFile = filename:join(Work, "image-id"),
    Status = run_to_log(Podman, [
        "build", "--no-cache", "--pull=always", "--platform=linux/amd64", "--iidfile", ImageFile,
        "--build-arg", "BASE_IMAGE=" ++ maps:get(base_image, Options),
        "--build-arg", "SNAPSHOT=" ++ maps:get(snapshot, Options),
        "--file", filename:join(Work, "Containerfile"), Work
    ], maps:get(environment_timeout, Options) * 1000, filename:join(Work, "build.log")),
    check(Status =:= 0, "Container image build failed; see retained build log"),
    Image = string:trim(read_regular(ImageFile, 1024)),
    check(
        re:run(Image, <<"^sha256:[0-9a-f]{64}$">>, [{capture, none}]) =:= match,
        "Invalid builder image identity"
    ),
    Evidence = [
        image_evidence(Podman, Image, Work, Name)
     || Name <- ["packages.tsv", "indexes.sha256", "downloads.sha256", "installed-archives.sha256"]
    ],
    check(
        read_regular(CaPath, 8388608) =:= Ca andalso read_regular(RecipePath, 1048576) =:= Recipe andalso
            read_regular(filename:join(Work, "bootstrap-ca.crt"), 8388608) =:= Ca andalso
            read_regular(filename:join(Work, "Containerfile"), 1048576) =:= Recipe andalso
            read_regular(ArchiveScriptPath, 1048576) =:= ArchiveScript andalso
            read_regular(filename:join(Work, "native-package-archives.sh"), 1048576) =:= ArchiveScript,
        "Builder inputs changed during execution"
    ),
    Report = #{
        <<"scope">> => <<"native-builder-environment-only">>,
        <<"base_image">> => list_to_binary(maps:get(base_image, Options)),
        <<"builder_image_id">> => Image,
        <<"snapshot">> => list_to_binary(maps:get(snapshot, Options)),
        <<"recipe_sha256">> => digest(Recipe),
        <<"archive_script_sha256">> => digest(ArchiveScript),
        <<"ca_bundle_sha256">> => digest(Ca),
        <<"evidence">> => maps:from_list(Evidence),
        <<"independent_provenance">> => false,
        <<"complete_inventory">> => false,
        <<"audit_performed">> => false
    },
    file_ok(
        file:write_file(filename:join(Work, "environment.json"), [json:encode(Report), $\n], [exclusive]),
        "write builder evidence"
    ),
    io:format("Native builder environment created; not a complete inventory or audit.~n").

image_evidence(Podman, Image, Work, Name) ->
    {Status, Bytes} = run(Podman, [
        "run", "--rm", "--network", "none", binary_to_list(Image),
        "cat", "/usr/share/opendsc-builder/" ++ Name
    ], 120000),
    check(Status =:= 0 andalso byte_size(Bytes) > 0, "Cannot inspect builder evidence"),
    file_ok(file:write_file(filename:join(Work, Name), Bytes, [exclusive]), "retain builder evidence"),
    {list_to_binary(Name), digest(Bytes)}.

read_regular(Path, Limit) ->
    case file:read_file_info(Path) of
        {ok, #file_info{type = regular, size = Size}} when Size > 0, Size =< Limit ->
            case file:read_file(Path) of
                {ok, Bytes} when byte_size(Bytes) =:= Size -> Bytes;
                {ok, _} -> fail("File changed during reading: ~ts", [Path]);
                {error, Reason} -> fail("Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
            end;
        {ok, _} ->
            fail("Invalid file or size: ~ts", [Path]);
        {error, Reason} ->
            fail("Cannot inspect ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

executable(Name) ->
    case os:find_executable(Name) of
        false -> fail("Required executable unavailable: ~ts", [Name]);
        Path -> Path
    end.

run_to_log(Path, Args, Timeout, LogPath) ->
    Log = case file:open(LogPath, [write, binary, raw, exclusive]) of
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
                ok -> collect_log(Port, Log, Size + byte_size(Data), Deadline);
                {error, Reason} ->
                    close_port(Port),
                    fail("Cannot write build log: ~ts", [file:format_error(Reason)])
            end;
        {Port, {data, _}} ->
            close_port(Port),
            fail("Container command output exceeded 32 MiB; see retained build log", []);
        {Port, {exit_status, Status}} ->
            Status
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        close_port(Port),
        fail("Container command timed out; see retained build log", [])
    end.

run(Path, Args, Timeout) ->
    Port = open_port({spawn_executable, Path}, [
        binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}
    ]),
    collect(Port, [], 0, erlang:monotonic_time(millisecond) + Timeout).

collect(Port, Chunks, Size, Deadline) ->
    receive
        {Port, {data, Data}} when Size + byte_size(Data) =< 33554432 ->
            collect(Port, [Data | Chunks], Size + byte_size(Data), Deadline);
        {Port, {data, _}} ->
            close_port(Port),
            fail("Container command output exceeded 32 MiB", []);
        {Port, {exit_status, Status}} ->
            {Status, iolist_to_binary(lists:reverse(Chunks))}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        close_port(Port),
        fail("Container command timed out", [])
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
file_ok({error, Reason}, Context) ->
    fail("Cannot ~ts: ~ts", [Context, file:format_error(Reason)]).

fail(Format, Args) ->
    throw({native_builder_error, io_lib:format(Format, Args)}).

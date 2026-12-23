#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main(Args) ->
    try
        dispatch(Args)
    catch
        throw:{release_error, Message} ->
            io:format(standard_error, "Release verification failed: ~ts~n", [Message]),
            halt(1);
        Class:Reason:Stack ->
            io:format(standard_error, "Release verifier error (~p): ~tp~n~tp~n", [
                Class, Reason, Stack
            ]),
            halt(1)
    end.

dispatch(["prepare" | Args]) ->
    run(prepare, Args);
dispatch(["preflight" | Args]) ->
    run(preflight, Args);
dispatch(["verify" | Args]) ->
    run(verify, Args);
dispatch(["retry-plan" | Args]) ->
    run(retry_plan_command, Args);
dispatch(_) ->
    fail("Usage: verify_release.escript preflight|prepare|verify|retry-plan [options]", []).

run(preflight, Args) ->
    Options = options(Args),
    Tag = required(tag, Options),
    Revision = required(revision, Options),
    verify_checkout(Tag, Revision),
    verify_strict_baseline(),
    Version = require_metadata(
        Tag,
        application_version(application_manifest_path(".")),
        relx_version("rebar.config")
    ),
    io:format("Release preflight passed for ~ts (~ts) at ~ts~n", [Tag, Version, Revision]);
run(prepare, Args) ->
    Options = options(Args),
    Tag = required(tag, Options),
    Revision = required(revision, Options),
    BomPath = required(bom, Options),
    Output = required(output_dir, Options),
    verify_checkout(Tag, Revision),
    verify_strict_baseline(),
    Version = require_metadata(
        Tag,
        application_version(application_manifest_path(".")),
        relx_version("rebar.config")
    ),
    Bom0 = decode_bom(BomPath),
    ensure(
        metadata_property(Bom0, <<"opendsc:complete-release">>) =:= <<"true">>,
        "Dependency inventory is incomplete; no release draft or assets may be created",
        []
    ),
    Bom = stamp_bom(Bom0, Tag, Revision),
    {ok, Lock} = file:consult("config/tooling.lock"),
    {Otp, Rebar} = source_references(hd(Lock)),
    require_bom(Bom, Version, Revision, Otp, Rebar),
    ok = filelib:ensure_dir(filename:join(Output, "placeholder")),
    ok = write(BomPath, [json:encode(Bom), $\n]),
    ok = write(filename:join(Output, "release-notes.md"), release_notes(Tag, Revision, Otp, Rebar)),
    ok = write(
        filename:join(Output, "opendsc-" ++ text(Tag) ++ "-source-inventories.txt"),
        source_inventory_text(Otp, Rebar)
    ),
    io:format("Release bundle prepared for ~ts at ~ts~n", [Tag, Revision]);
run(verify, Args) ->
    Options = options(Args),
    Tag = required(tag, Options),
    Revision = required(revision, Options),
    BomPath = required(bom, Options),
    RefsPath = required(source_refs, Options),
    verify_checkout(Tag, Revision),
    verify_strict_baseline(),
    Version = require_metadata(
        Tag,
        application_version(application_manifest_path(".")),
        relx_version("rebar.config")
    ),
    Bom = decode_bom(BomPath),
    {ok, Lock} = file:consult("config/tooling.lock"),
    {Otp, Rebar} = source_references(hd(Lock)),
    require_bom(Bom, Version, Revision, Otp, Rebar),
    ensure(
        read(RefsPath) =:= source_inventory_text(Otp, Rebar),
        "Attached toolchain source-inventory references differ from the lock",
        []
    ),
    io:format("Release inputs remain verified for ~ts at ~ts~n", [Tag, Revision]);
run(retry_plan_command, Args) ->
    Options = options(Args),
    Tag = required(tag, Options),
    Revision = required(revision, Options),
    ExpectedBody = read(required(notes, Options)),
    ExpectedAssets = expected_assets(required(asset, Options)),
    ReleasePath = required(release_json, Options),
    Plan =
        case ReleasePath of
            "none" ->
                retry_plan(undefined, Tag, Revision, ExpectedAssets, ExpectedBody);
            _ ->
                Release0 = decode_bom(ReleasePath),
                Release = downloaded_assets(Release0, required(existing_dir, Options)),
                retry_plan(Release, Tag, Revision, ExpectedAssets, ExpectedBody)
        end,
    case Plan of
        {ok, create_draft} ->
            io:format("CREATE_DRAFT~n");
        {ok, {upload, Names}} ->
            lists:foreach(fun(Name) -> io:format("UPLOAD ~ts~n", [Name]) end, Names);
        {ok, publish} ->
            io:format("PUBLISH~n");
        {ok, already_published} ->
            io:format("ALREADY_PUBLISHED~n");
        {error, Message} ->
            fail("Release retry rejected: ~ts", [Message])
    end.

options(Args) ->
    options(Args, #{}).

options([], Acc) ->
    Acc;
options(["--asset", Value | Rest], Acc) ->
    options(Rest, Acc#{asset => maps:get(asset, Acc, []) ++ [Value]});
options([Flag, Value | Rest], Acc) ->
    Key =
        case Flag of
            "--tag" -> tag;
            "--revision" -> revision;
            "--bom" -> bom;
            "--source-refs" -> source_refs;
            "--output-dir" -> output_dir;
            "--release-json" -> release_json;
            "--existing-dir" -> existing_dir;
            "--notes" -> notes;
            _ -> fail("Unknown option: ~ts", [Flag])
        end,
    input(not maps:is_key(Key, Acc), "Duplicate option ~s", [Flag]),
    options(Rest, Acc#{Key => Value});
options(Args, _) ->
    fail("Incomplete options: ~tp", [Args]).

required(Key, Map) ->
    case maps:find(Key, Map) of
        {ok, Value} -> Value;
        error -> fail("Missing required option ~p", [Key])
    end.

semver(Tag0) ->
    Tag = text(Tag0),
    case
        re:run(
            Tag,
            "^v(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\z",
            [{capture, [1, 2, 3], list}]
        )
    of
        {match, [Major, Minor, Patch]} ->
            {ok, string:join([Major, Minor, Patch], ".")};
        nomatch ->
            {error, "Expected a full vMAJOR.MINOR.PATCH SemVer tag"}
    end.

validate_metadata(Tag, AppVersion0, RelxVersion0) ->
    case semver(Tag) of
        {ok, Version} ->
            AppVersion = text(AppVersion0),
            RelxVersion = text(RelxVersion0),
            case {AppVersion, RelxVersion} of
                {Version, Version} ->
                    {ok, Version};
                _ ->
                    {error,
                        io_lib:format(
                            "Tag ~ts, application ~ts, and relx ~ts versions must match",
                            [text(Tag), AppVersion, RelxVersion]
                        )}
            end;
        Error ->
            Error
    end.

require_metadata(Tag, AppVersion, RelxVersion) ->
    case validate_metadata(Tag, AppVersion, RelxVersion) of
        {ok, Version} -> Version;
        {error, Message} -> fail("Release metadata rejected: ~ts", [Message])
    end.

verify_checkout(Tag, Revision0) ->
    Revision = text(Revision0),
    input(
        re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
        "Invalid source revision",
        []
    ),
    _ = require_metadata(
        Tag,
        application_version(application_manifest_path(".")),
        relx_version("rebar.config")
    ),
    {0, Head} = git(["rev-parse", "--verify", "HEAD"]),
    ensure(
        string:trim(text(Head)) =:= Revision,
        "Checked-out revision differs from release revision",
        []
    ),
    {0, TagCommit} = git(["rev-parse", "--verify", "refs/tags/" ++ text(Tag) ++ "^{commit}"]),
    ensure(
        string:trim(text(TagCommit)) =:= Revision,
        "Version tag does not resolve to the release revision",
        []
    ),
    MainReachable =
        case git_status(["merge-base", "--is-ancestor", Revision, "refs/remotes/origin/main"]) of
            {0, _} -> true;
            {1, _} -> false;
            {Status, Output} -> fail("Cannot check main reachability (~p): ~ts", [Status, Output])
        end,
    {0, RemoteTags} = git([
        "ls-remote",
        "--exit-code",
        "origin",
        "refs/tags/" ++ text(Tag),
        "refs/tags/" ++ text(Tag) ++ "^{}"
    ]),
    case
        validate_reachability(
            Revision,
            string:trim(text(TagCommit)),
            MainReachable,
            remote_tag_commit(text(RemoteTags))
        )
    of
        ok -> ok;
        {error, Message} -> fail("Release reachability rejected: ~ts", [Message])
    end,
    ok.

verify_strict_baseline() ->
    case strict_mode(os:getenv("OPENDSC_OTP_MODE")) of
        ok -> ok;
        {error, Message} -> fail("Release cannot use an OTP compatibility override: ~ts", [Message])
    end,
    Escc =
        case os:find_executable("escript") of
            false -> fail("escript is unavailable", []);
            Path -> Path
        end,
    Script = filename:absname("scripts/check_otp.escript"),
    case capture(Escc, [Script], [{"OPENDSC_OTP_MODE", "strict"}], 30000) of
        {0, _} ->
            ok;
        {Status, Output} ->
            fail("Exact strict OTP baseline check failed (~p): ~ts", [Status, Output])
    end.

strict_mode(false) -> ok;
strict_mode(undefined) -> ok;
strict_mode("strict") -> ok;
strict_mode(<<"strict">>) -> ok;
strict_mode(Mode) -> {error, io_lib:format("expected strict mode, got ~tp", [Mode])}.

validate_reachability(Revision0, TagCommit0, MainReachable, RemoteTagCommit0) ->
    Revision = text(Revision0),
    TagCommit = text(TagCommit0),
    RemoteTagCommit = text(RemoteTagCommit0),
    try
        input(
            re:run(Revision, "^[0-9a-f]{40}\\z", [{capture, none}]) =:= match,
            "Invalid revision",
            []
        ),
        ensure(TagCommit =:= Revision, "Tag does not resolve to the verified revision", []),
        ensure(MainReachable =:= true, "Tagged revision is not reachable from protected main", []),
        ensure(
            RemoteTagCommit =:= Revision, "Remote tag does not point at the verified revision", []
        ),
        ok
    catch
        throw:{release_error, Message} -> {error, Message}
    end.

application_manifest_path(Root) ->
    Relocated = filename:join([Root, "apps", "nf", "opendsc", "src", "opendsc.app.src"]),
    case file:read_file_info(Relocated) of
        {ok, #file_info{type = regular}} -> Relocated;
        {error, enoent} -> filename:join([Root, "src", "opendsc.app.src"]);
        Error -> fail("Cannot inspect application metadata in ~ts: ~tp", [Relocated, Error])
    end.

application_version(Path) ->
    case file:consult(Path) of
        {ok, [{application, opendsc, Props}]} ->
            version_text(proplists:get_value(vsn, Props), "application version");
        Error ->
            fail("Cannot read application metadata in ~ts: ~tp", [Path, Error])
    end.

relx_version(Path) ->
    case file:consult(Path) of
        {ok, Terms} ->
            Relx = proplists:get_value(relx, Terms, invalid),
            case lists:keyfind(release, 1, Relx) of
                {release, {opendsc, Value}, _} ->
                    version_text(Value, "relx version");
                _ ->
                    fail("Missing relx release metadata in ~ts", [Path])
            end;
        Error ->
            fail("Cannot read relx metadata in ~ts: ~tp", [Path, Error])
    end.

version_text(Value, _) when is_list(Value), Value =/= [] ->
    Value;
version_text(Value, _) when is_binary(Value), byte_size(Value) > 0 ->
    binary_to_list(Value);
version_text(Value, Context) ->
    fail("Invalid ~s: ~tp", [Context, Value]).

decode_bom(Path) ->
    case json:decode(read(Path)) of
        Map when is_map(Map) -> Map;
        _ -> fail("JSON file must contain an object: ~ts", [Path])
    end.

stamp_bom(Bom0, Tag, Revision) ->
    Metadata0 = field(Bom0, <<"metadata">>, #{}),
    Properties0 = field(Metadata0, <<"properties">>, []),
    Metadata = Metadata0#{
        <<"properties">> => set_property(
            set_property(Properties0, <<"opendsc:release-tag">>, text(Tag)),
            <<"opendsc:source-revision">>,
            text(Revision)
        )
    },
    Bom0#{<<"metadata">> => Metadata}.

validate_bom(Bom, Version0, Revision0, Otp, Rebar) ->
    Version = text(Version0),
    Revision = text(Revision0),
    try
        ensure(
            field(Bom, <<"bomFormat">>, invalid) =:= <<"CycloneDX">>, "Invalid CycloneDX format", []
        ),
        ensure(
            field(Bom, <<"specVersion">>, invalid) =:= cyclonedx_bom_version(),
            "Unsupported CycloneDX version",
            []
        ),
        Metadata = field(Bom, <<"metadata">>, invalid),
        Project = field(Metadata, <<"component">>, invalid),
        ensure(
            field(Project, <<"name">>, invalid) =:= <<"opendsc">> andalso
                text(field(Project, <<"version">>, invalid)) =:= Version,
            "Inventory project/version differs from release metadata",
            []
        ),
        ensure(
            metadata_property(Bom, <<"opendsc:complete-release">>) =:= <<"true">>,
            "Inventory does not assert complete-release=true",
            []
        ),
        ensure(
            text(metadata_property(Bom, <<"opendsc:release-tag">>)) =:= "v" ++ Version andalso
                text(metadata_property(Bom, <<"opendsc:source-revision">>)) =:= Revision,
            "Inventory tag/revision differs from verified release",
            []
        ),
        Components = field(Bom, <<"components">>, invalid),
        Dependencies = field(Bom, <<"dependencies">>, invalid),
        ensure(
            is_list(Components) andalso Components =/= [] andalso is_list(Dependencies),
            "Invalid inventory graph",
            []
        ),
        Refs = [field(C, <<"bom-ref">>, invalid) || C <- Components],
        ensure(
            lists:all(fun is_binary/1, Refs) andalso length(Refs) =:= length(lists:usort(Refs)),
            "Invalid or duplicate component reference",
            []
        ),
        ensure(
            lists:sort(Refs) =:= lists:sort([field(D, <<"ref">>, invalid) || D <- Dependencies]),
            "Inventory graph/component membership differs",
            []
        ),
        lists:foreach(
            fun(D) ->
                ensure(
                    lists:all(
                        fun(Ref) -> lists:member(Ref, Refs) end, field(D, <<"dependsOn">>, invalid)
                    ),
                    "Inventory graph contains an unresolved edge",
                    []
                )
            end,
            Dependencies
        ),
        validate_groups_and_shipping(Components),
        validate_source_reference(Components, Otp),
        validate_source_reference(Components, Rebar),
        ok
    catch
        throw:{release_error, Message} -> {error, Message};
        error:Reason -> {error, io_lib:format("Malformed release inventory: ~tp", [Reason])}
    end.

cyclonedx_bom_version() ->
    case file:consult("config/tooling.lock") of
        {ok, [#{cyclonedx_specification := #{bom_version := Version}}]} when is_list(Version) ->
            list_to_binary(Version);
        _ ->
            fail("Invalid CycloneDX specification lock", [])
    end.

validate_groups_and_shipping(Components) ->
    Groups = [<<"runtime">>, <<"build">>, <<"documentation">>, <<"test">>],
    Seen = lists:foldl(
        fun(Component, Acc) ->
            Props = field(Component, <<"properties">>, invalid),
            GroupValue = property(Props, <<"opendsc:groups">>),
            ComponentGroups = binary:split(GroupValue, <<",">>, [global]),
            Shipped = property(Props, <<"opendsc:shipped">>),
            ensure(
                ComponentGroups =/= [] andalso
                    length(ComponentGroups) =:= length(lists:usort(ComponentGroups)) andalso
                    lists:all(fun(G) -> lists:member(G, Groups) end, ComponentGroups) andalso
                    (Shipped =:= <<"true">> orelse Shipped =:= <<"false">>),
                "Invalid dependency group or shipped attribution",
                []
            ),
            ensure(
                Shipped =/= <<"true">> orelse lists:member(<<"runtime">>, ComponentGroups),
                "Shipped component is missing runtime group",
                []
            ),
            lists:usort(ComponentGroups ++ Acc)
        end,
        [],
        Components
    ),
    ensure(
        lists:sort(Seen) =:= lists:sort(Groups),
        "Inventory is missing a required dependency group",
        []
    ),
    ensure(
        lists:any(
            fun(C) ->
                property(field(C, <<"properties">>, invalid), <<"opendsc:shipped">>) =:=
                    <<"true">>
            end,
            Components
        ),
        "Inventory does not identify any shipped components",
        []
    ).

validate_source_reference(Components, Expected) ->
    Repository = text(maps:get(repository, Expected)),
    Revision = text(maps:get(revision, Expected)),
    Matches = [
        C
     || C <- Components,
        property(field(C, <<"properties">>, invalid), <<"opendsc:source_repository">>) =:=
            list_to_binary(Repository)
    ],
    ensure(Matches =/= [], "Missing toolchain source inventory reference for " ++ Repository, []),
    ensure(
        lists:all(
            fun(C) ->
                Props = field(C, <<"properties">>, invalid),
                property(Props, <<"opendsc:source_revision">>) =:= list_to_binary(Revision)
            end,
            Matches
        ),
        "Toolchain source inventory reference differs from the locked source",
        []
    ).

metadata_property(Bom, Name) ->
    Metadata = field(Bom, <<"metadata">>, #{}),
    property(field(Metadata, <<"properties">>, []), Name).

property(Properties, Name) when is_list(Properties) ->
    case
        [field(P, <<"value">>, invalid) || P <- Properties, field(P, <<"name">>, invalid) =:= Name]
    of
        [Value] -> Value;
        _ -> invalid
    end;
property(_, _) ->
    invalid.

set_property(Properties, Name, Value) when is_list(Properties) ->
    [P || P <- Properties, field(P, <<"name">>, invalid) =/= Name] ++
        [#{<<"name">> => Name, <<"value">> => list_to_binary(text(Value))}].

source_references(Lock) ->
    Otp = source_reference(field(Lock, otp_release, #{})),
    Rebar = source_reference(field(Lock, rebar, #{})),
    {Otp, Rebar}.

require_bom(Bom, Version, Revision, Otp, Rebar) ->
    case validate_bom(Bom, Version, Revision, Otp, Rebar) of
        ok -> ok;
        {error, Message} -> fail("Release inventory rejected: ~ts", [Message])
    end.

source_reference(Entry) ->
    Repository = text(field(Entry, source_repository, invalid)),
    Ref = text(field(Entry, source_ref, invalid)),
    Revision = text(field(Entry, source_revision, invalid)),
    input(
        lists:prefix("https://", Repository) andalso Ref =/= "" andalso
            re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
        "Invalid locked toolchain source reference",
        []
    ),
    Base =
        case lists:suffix(".git", Repository) of
            true -> lists:sublist(Repository, length(Repository) - 4);
            false -> Repository
        end,
    #{repository => Repository, revision => Revision, inventory => Base ++ "/tree/" ++ Ref}.

release_notes(Tag, Revision, Otp, Rebar) ->
    iolist_to_binary([
        "# OpenDSC ",
        text(Tag),
        "\n\n",
        "OpenDSC-Release-Revision: ",
        text(Revision),
        "\n\n",
        "Toolchain source inventories:\n",
        "- OTP: ",
        text(maps:get(inventory, Otp)),
        "\n",
        "- rebar3: ",
        text(maps:get(inventory, Rebar)),
        "\n"
    ]).

source_inventory_text(Otp, Rebar) ->
    iolist_to_binary([
        "OTP ",
        text(maps:get(revision, Otp)),
        " ",
        text(maps:get(inventory, Otp)),
        "\n",
        "rebar3 ",
        text(maps:get(revision, Rebar)),
        " ",
        text(maps:get(inventory, Rebar)),
        "\n"
    ]).

retry_plan(undefined, Tag, Revision, ExpectedAssets, _ExpectedBody) when is_map(ExpectedAssets) ->
    case retry_identity(Tag, Revision) andalso map_size(ExpectedAssets) > 0 of
        true -> {ok, create_draft};
        false -> {error, "Invalid release tag, revision, or expected assets"}
    end;
retry_plan(Release, Tag0, Revision0, ExpectedAssets, ExpectedBody) when is_map(Release) ->
    Tag = list_to_binary(text(Tag0)),
    Revision = text(Revision0),
    Expected = normalize_expected_assets(ExpectedAssets),
    Assets = field(Release, <<"assets">>, invalid),
    Body = field(Release, <<"body">>, invalid),
    Draft = field(Release, <<"draft">>, invalid),
    Published = field(Release, <<"published_at">>, invalid),
    try
        ensure(retry_identity(Tag, Revision), "Invalid release tag or revision", []),
        ensure(
            field(Release, <<"tag_name">>, invalid) =:= Tag,
            "Existing release has a different tag",
            []
        ),
        BodyBytes = unicode:characters_to_binary(text(Body)),
        ensure(
            string:trim(text(BodyBytes)) =:= string:trim(text(ExpectedBody)) andalso
                binary:match(BodyBytes, list_to_binary("OpenDSC-Release-Revision: " ++ Revision)) =/=
                    nomatch,
            "Existing release notes do not match the immutable revision",
            []
        ),
        ensure(
            is_list(Assets) andalso (Draft =:= true orelse Draft =:= false),
            "Invalid existing release state",
            []
        ),
        Existing = existing_asset_map(Assets),
        ensure(
            lists:all(fun(Name) -> maps:is_key(Name, Expected) end, maps:keys(Existing)),
            "Existing release has unexpected assets",
            []
        ),
        maps:foreach(
            fun(Name, Digest) ->
                case maps:find(Name, Expected) of
                    {ok, Digest} ->
                        ok;
                    {ok, _} ->
                        fail("Existing asset conflicts with the expected immutable asset: ~ts", [
                            Name
                        ]);
                    error ->
                        fail("Existing release has unexpected asset: ~ts", [Name])
                end
            end,
            Existing
        ),
        Missing = lists:sort([Name || Name <- maps:keys(Expected), not maps:is_key(Name, Existing)]),
        case Draft of
            true ->
                ensure(
                    Published =:= null orelse Published =:= invalid,
                    "Draft release has a published timestamp",
                    []
                ),
                case Missing of
                    [] -> {ok, publish};
                    _ -> {ok, {upload, Missing}}
                end;
            false ->
                ensure(
                    Published =/= null andalso Published =/= invalid,
                    "Published release lacks a publication timestamp",
                    []
                ),
                ensure(Missing =:= [], "Published release is missing required assets", []),
                {ok, already_published}
        end
    catch
        throw:{release_error, Message} -> {error, Message};
        error:Reason -> {error, io_lib:format("Invalid existing release: ~tp", [Reason])}
    end;
retry_plan(_, _, _, _, _) ->
    {error, "Invalid existing release state"}.

retry_identity(Tag, Revision) ->
    case semver(Tag) of
        {ok, _} -> re:run(text(Revision), "^[0-9a-f]{40}$", [{capture, none}]) =:= match;
        _ -> false
    end.

existing_asset_map(Assets) ->
    lists:foldl(
        fun(Asset, Acc) ->
            Name = field(Asset, <<"name">>, invalid),
            Digest0 = field(Asset, <<"sha256">>, field(Asset, <<"digest">>, invalid)),
            Digest = strip_sha256(Digest0),
            ensure(
                is_binary(Name) andalso
                    filename:basename(binary_to_list(Name)) =:= binary_to_list(Name) andalso
                    is_binary(Digest) andalso
                    re:run(Digest, "^[0-9a-f]{64}$", [{capture, none}]) =:= match andalso
                    not maps:is_key(Name, Acc),
                "Invalid, duplicate, or unverifiable existing release asset",
                []
            ),
            Acc#{Name => binary_to_list(Digest)}
        end,
        #{},
        Assets
    ).

strip_sha256(<<"sha256:", Digest/binary>>) -> Digest;
strip_sha256(Digest) when is_binary(Digest) -> Digest;
strip_sha256(_) -> invalid.

expected_assets(Paths) when is_list(Paths), Paths =/= [] ->
    lists:foldl(
        fun(Path, Acc) ->
            Name = filename:basename(Path),
            input(
                Name =/= "" andalso not maps:is_key(Name, Acc),
                "Duplicate or invalid expected asset name",
                []
            ),
            Acc#{Name => hash(read(Path))}
        end,
        #{},
        Paths
    );
expected_assets(_) ->
    fail("At least one --asset path is required", []).

normalize_expected_assets(Assets) when is_map(Assets), map_size(Assets) > 0 ->
    maps:from_list([
        {list_to_binary(text(Name)), text(Digest)}
     || {Name, Digest} <- maps:to_list(Assets)
    ]);
normalize_expected_assets(_) ->
    fail("Expected release assets must be a non-empty map", []).

downloaded_assets(Release, Directory) ->
    Assets = field(Release, <<"assets">>, invalid),
    input(is_list(Assets), "Invalid release asset list", []),
    Updated = [
        begin
            Name = binary_to_list(field(Asset, <<"name">>, invalid)),
            input(filename:basename(Name) =:= Name, "Invalid release asset name", []),
            Path = filename:join(Directory, Name),
            Asset#{<<"sha256">> => list_to_binary(hash(read(Path)))}
        end
     || Asset <- Assets
    ],
    Release#{<<"assets">> => Updated}.

remote_tag_commit(Output) ->
    Lines = string:lexemes(Output, "\r\n"),
    Peeled = [Hash || Line <- Lines, {Hash, Ref} <- [remote_line(Line)], lists:suffix("^{}", Ref)],
    Direct = [Hash || Line <- Lines, {Hash, Ref} <- [remote_line(Line)], Ref =/= ""],
    case Peeled ++ Direct of
        [Commit | _] -> Commit;
        [] -> fail("Remote version tag is missing", [])
    end.

remote_line(Line) ->
    case string:split(Line, "\t", all) of
        [Hash, Ref] -> {Hash, Ref};
        _ -> {"", ""}
    end.

git(Args) ->
    Git =
        case os:find_executable("git") of
            false -> fail("git is unavailable", []);
            Path -> Path
        end,
    case git_status(Args, Git) of
        {Status, Output} when Status =:= 0 -> {Status, Output};
        {Status, Output} ->
            fail("git ~ts failed (~p): ~ts", [string:join(Args, " "), Status, Output])
    end.

git_status(Args) ->
    Git =
        case os:find_executable("git") of
            false -> fail("git is unavailable", []);
            Path -> Path
        end,
    git_status(Args, Git).

git_status(Args, Git) ->
    capture(Git, Args, [], 30000).

capture(Executable, Args, Env, Timeout) ->
    Port = open_port(
        {spawn_executable, Executable},
        [binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}, {env, Env}]
    ),
    collect(Port, [], erlang:monotonic_time(millisecond) + Timeout).

collect(Port, Acc, Deadline) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    if
        Remaining =< 0 ->
            port_close(Port),
            {124, iolist_to_binary(lists:reverse(Acc))};
        true ->
            receive
                {Port, {data, Bytes}} ->
                    collect(Port, [Bytes | Acc], Deadline);
                {Port, {exit_status, Status}} ->
                    {Status, iolist_to_binary(lists:reverse(Acc))}
            after Remaining ->
                port_close(Port),
                {124, iolist_to_binary(lists:reverse(Acc))}
            end
    end.

field(Map, Key, Default) when is_map(Map), is_atom(Key) ->
    maps:get(Key, Map, Default);
field(Map, Key, Default) when is_map(Map), is_binary(Key) ->
    case maps:find(Key, Map) of
        {ok, Value} ->
            Value;
        error ->
            Atom =
                try
                    binary_to_existing_atom(Key, utf8)
                catch
                    error:badarg -> undefined
                end,
            case Atom of
                undefined -> Default;
                _ -> maps:get(Atom, Map, Default)
            end
    end;
field(_, _, Default) ->
    Default.

text(Value) when is_binary(Value) -> binary_to_list(Value);
text(Value) when is_list(Value) -> Value;
text(Value) -> io_lib:format("~tp", [Value]).

read(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} -> Bytes;
        {error, Reason} -> fail("Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

write(Path, Data) ->
    case file:write_file(Path, Data) of
        ok -> ok;
        {error, Reason} -> fail("Cannot write ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

hash(Bytes) ->
    string:lowercase(binary:encode_hex(crypto:hash(sha256, Bytes))).

input(true, _, _) -> ok;
input(false, Format, Args) -> fail(Format, Args).

ensure(true, _, _) -> ok;
ensure(false, Format, Args) -> fail(Format, Args).

fail(Format, Args) ->
    throw({release_error, lists:flatten(io_lib:format(Format, Args))}).

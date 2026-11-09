#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    try
        ScriptRoot = filename:absname(
            filename:join(filename:dirname(escript:script_name()), "..")
        ),
        Root = arguments(Args, ScriptRoot),
        {ok, Readme} = read_file(Root, "README.md"),
        {ok, Plan} = read_file(Root, filename:join(["docs", "project-plan.md"])),
        {ok, Changelog} = read_file(Root, "CHANGELOG.md"),
        check_structure(Readme, Root),
        check_feature_status(Readme, Plan),
        check_release_claims(Readme, Changelog),
        io:format("README structure, feature statuses, and release claims are consistent.~n")
    catch
        throw:{readme_error, Message} ->
            io:format(standard_error, "README check failed: ~ts~n", [Message]),
            halt(1);
        error:Reason ->
            io:format(standard_error, "README check failed: ~tp~n", [Reason]),
            halt(2)
    end.

arguments(["--check"], Root) ->
    Root;
arguments(["--check", "--root", Path], _Root) when Path =/= [] ->
    filename:absname(Path);
arguments(_, _) ->
    fail("Usage: check_readme.escript --check [--root DIRECTORY]").

read_file(Root, Relative) ->
    Path = filename:join(Root, Relative),
    case file:read_file(Path) of
        {ok, Bytes} -> {ok, Bytes};
        {error, Reason} -> fail("Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

check_structure(Readme, Root) ->
    ExpectedHeadings = [
        <<"## What OpenDSC is">>,
        <<"## Status">>,
        <<"## Capabilities">>,
        <<"## Requirements">>,
        <<"## Quick start">>,
        <<"## Configuration">>,
        <<"## Documentation">>,
        <<"## Standards">>,
        <<"## Project layout">>,
        <<"## Contributing, security and license">>
    ],
    Headings = [
        string:trim(Line)
     || Line <- lines(Readme),
        re:run(Line, <<"^##\\s+">>) =/= nomatch
    ],
    require(
        binary:match(Readme, <<"# OpenDSC">>) =:= {0, 9},
        "README must start with the project title"
    ),
    require(
        Headings =:= ExpectedHeadings,
        "README section headings do not follow the eleven-section project-plan order"
    ),
    require(
        contains(Readme, <<"**CI:**">>) andalso contains(Readme, <<"**Combined core coverage:**">>),
        "README must state CI and combined core coverage indicators"
    ),
    require(contains(Readme, <<"**Learning project.**">>), "README is missing the learning-project notice"),
    require(
        contains(Readme, <<"local acceptance, including T051, passed on Linux">>) andalso
            contains(Readme, <<"does not establish">>) andalso
            contains(Readme, <<"production deployment acceptance">>),
        "README must distinguish F1's local T051 pass from production deployment acceptance"
    ),
    check_documentation_links(Readme, Root).

check_documentation_links(Readme, Root) ->
    Links = [
        "docs/project-plan.md",
        "docs/getting-started.md",
        "docs/installation.md",
        "docs/configuration.md",
        "docs/architecture.md",
        "docs/deployment.md",
        "docs/backends.md",
        "docs/operations/lifecycle.md",
        "docs/operations/troubleshooting.md",
        "docs/operations/log-events.md",
        "docs/operations/alarms.md",
        "docs/operations/monitoring.md",
        "docs/api/README.md",
        "docs/interop/README.md",
        "docs/development/architecture.md",
        "docs/development/coding-guidelines.md",
        "docs/development/module-design.md",
        "docs/development/behaviours.md",
        "docs/development/backend-development.md",
        "docs/development/event-processing.md",
        "docs/development/testing.md"
    ],
    lists:foreach(
        fun(Relative) ->
            require(
                contains(Readme, list_to_binary(Relative)) andalso
                    filelib:is_regular(filename:join(Root, Relative)),
                "README is missing an existing documentation link: ~ts",
                [Relative]
            )
        end,
        Links
    ).

check_feature_status(Readme, Plan) ->
    ReadmeRows = parse_table(Readme, <<"## Status">>, 3),
    PlanRows = parse_table(Plan, <<"## 7. Roadmap">>, 5),
    Expected = [list_to_binary("F" ++ integer_to_list(N)) || N <- lists:seq(1, 25)],
    ReadmeIds = [Id || {Id, _Status} <- ReadmeRows],
    PlanIds = [Id || {Id, _Status} <- PlanRows],
    require(ReadmeIds =:= Expected, "README feature IDs are missing, extra, or out of order"),
    require(PlanIds =:= Expected, "roadmap feature IDs are missing, extra, or out of order"),
    require(
        ReadmeRows =:= PlanRows,
        "README feature statuses disagree with the docs/project-plan.md roadmap"
    ).

parse_table(Content, Heading, ColumnCount) ->
    Section = section(Content, Heading),
    Rows = [
        parse_row(Line, ColumnCount)
     || Line <- lines(Section),
        re:run(Line, <<"^\\s*\\|\\s*F">>) =/= nomatch
    ],
    Ids = [Id || {Id, _Status} <- Rows],
    require(length(Ids) =:= length(lists:usort(Ids)), "feature table contains duplicate IDs"),
    Rows.

section(Content, Heading) ->
    require(count_subbinary(Content, Heading) =:= 1, "expected exactly one section: ~ts", [Heading]),
    [_Before, Section0] = binary:split(Content, Heading),
    case binary:match(Section0, <<"\n## ">>) of
        {Index, _Length} -> binary:part(Section0, 0, Index);
        nomatch -> Section0
    end.

parse_row(Line, ColumnCount) ->
    case binary:split(Line, <<"|">>, [global]) of
        [<<>> | Fields0] when length(Fields0) =:= ColumnCount + 1 ->
            Fields = lists:sublist(Fields0, ColumnCount),
            [Id0 | Tail] = Fields,
            Id = string:trim(Id0),
            Status = string:trim(lists:last(Tail)),
            NonEmpty = lists:all(fun(Field) -> string:trim(Field) =/= <<>> end, Tail),
            require(
                re:run(Id, <<"^F[1-9][0-9]*$">>) =/= nomatch andalso NonEmpty,
                "malformed feature row: ~ts",
                [Line]
            ),
            {Id, Status};
        _ ->
            fail("malformed feature row: ~ts", [Line])
    end.

check_release_claims(Readme, Changelog) ->
    require(contains(Changelog, <<"## [Unreleased]">>), "CHANGELOG.md is missing its Unreleased section"),
    require(
        lists:all(fun(Increment) -> contains(Changelog, <<"- ", Increment/binary, " ">>) end,
            [<<"F1">>, <<"F2">>, <<"F3">>]),
        "CHANGELOG.md must retain F1, F2 and F3 entries"
    ),
    ReleaseVersions = [
        Version
     || Line <- lines(Changelog),
        {match, [Version]} <- [
            re:run(
                Line,
                <<"^## \\[([0-9]+\\.[0-9]+\\.[0-9]+)\\](?: - .*)?$">>,
                [{capture, [1], binary}]
            )
        ]
    ],
    case ReleaseVersions of
        [] ->
            require(
                contains(Readme, <<"Nothing is released yet.">>) andalso
                    contains(Changelog, <<"not yet been published">>),
                "README release claim disagrees with the unreleased changelog"
            );
        _ ->
            require(
                not contains(Readme, <<"Nothing is released yet.">>),
                "README claims no release although CHANGELOG.md contains a release"
            ),
            Latest = hd(ReleaseVersions),
            require(
                contains(Readme, <<"Latest release: v", Latest/binary>>),
                "README does not identify the latest changelog release"
            )
    end.

lines(Content) ->
    binary:split(Content, <<"\n">>, [global]).

contains(Content, Fragment) ->
    binary:match(Content, Fragment) =/= nomatch.

count_subbinary(Content, Fragment) ->
    length(binary:matches(Content, Fragment)).

require(true, _Format) ->
    ok;
require(false, Format) ->
    fail(Format).

require(true, _Format, _Args) ->
    ok;
require(false, Format, Args) ->
    fail(Format, Args).

fail(Format) ->
    fail(Format, []).

fail(Format, Args) ->
    throw({readme_error, lists:flatten(io_lib:format(Format, Args))}).

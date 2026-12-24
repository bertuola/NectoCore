#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    try
        ScriptDirectory = filename:dirname(filename:absname(escript:script_name())),
        Root = arguments(Args, ScriptDirectory),
        Path = filename:join(Root, "README.md"),
        Readme =
            case file:read_file(Path) of
                {ok, Bytes} ->
                    Bytes;
                {error, ReadError} ->
                    fail("Cannot read ~ts: ~ts", [Path, file:format_error(ReadError)])
            end,
        check_readme(Readme, Root),
        io:format("README title, CI badge, licence section and relative links are valid.~n")
    catch
        throw:{readme_error, Message} ->
            io:format(standard_error, "README check failed: ~ts~n", [Message]),
            halt(1);
        error:Reason ->
            io:format(standard_error, "README check failed: ~tp~n", [Reason]),
            halt(2)
    end.

arguments(["--check"], ScriptDirectory) ->
    repository_root(ScriptDirectory);
arguments(["--check", "--root", Path], _Root) when Path =/= [] ->
    filename:absname(Path);
arguments(_, _) ->
    fail("Usage: check_readme.escript --check [--root DIRECTORY]", []).

repository_root(Directory) ->
    case filelib:is_regular(filename:join(Directory, "rebar.config")) of
        true ->
            Directory;
        false ->
            Parent = filename:dirname(Directory),
            case Parent =:= Directory of
                true -> fail("Cannot find repository root containing rebar.config", []);
                false -> repository_root(Parent)
            end
    end.

check_readme(Readme, Root) ->
    [Title | _] = binary:split(Readme, <<"\n">>),
    require(string:trim(Title) =:= <<"# NectoCore">>, "README title must be NectoCore", []),
    Text = markdown_text(Readme),
    Badge =
        <<
            "!\\[[^]\\r\\n]*\\]\\(https://github\\.com/bertuola/NectoCore/"
            "actions/workflows/fast\\.yml/badge\\.svg(?:\\?[^\\s)]*)?\\)"
        >>,
    require(re:run(Text, Badge) =/= nomatch, "README must contain the fast.yml CI badge", []),
    License = <<"^#{1,6}[ \\t]+[^\\r\\n]*\\b(?:license|licence)\\b">>,
    require(
        re:run(Text, License, [multiline, caseless]) =/= nomatch,
        "README must contain a licence section",
        []
    ),
    Inline = <<
        "\\]\\([ \\t]*(?:<([^>\\r\\n]*)>|((?:\\\\.|[^\\s()\\\\]|\\((?2)\\))*))"
        "(?:[ \\t]+(?:\"[^\"]*\"|'[^']*'|\\([^)]*\\)))?[ \\t]*\\)"
    >>,
    Reference = <<
        "^[ \\t]{0,3}\\[[^]\\r\\n]+\\]:[ \\t]*"
        "(?:<([^>\\r\\n]*)>|((?:\\\\.|[^\\s()\\\\]|\\((?2)\\))+))"
    >>,
    Html = <<
        "<(?:a|img)\\b[^>]*\\b(?:href|src)\\s*=\\s*"
        "(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'=<>`]+))"
    >>,
    Links =
        captures(Text, Inline, []) ++
            captures(Text, Reference, [multiline]) ++
            captures(Text, Html, [caseless]),
    lists:foreach(fun(Link) -> check_link(Link, Root) end, Links).

markdown_text(Readme) ->
    Patterns = [
        <<"(?s)<!--.*?-->">>,
        <<"(?ms)^[ \\t]{0,3}(`{3,}|~{3,})[^\\n]*\\n.*?^[ \\t]{0,3}\\1[ \\t]*\\r?$">>,
        <<"(?s)(`+).*?\\1">>
    ],
    lists:foldl(
        fun(Pattern, Text) -> re:replace(Text, Pattern, <<>>, [global, {return, binary}]) end,
        Readme,
        Patterns
    ).

captures(Text, Pattern, Options) ->
    case re:run(Text, Pattern, [global, {capture, all_but_first, binary} | Options]) of
        {match, Matches} -> [first_capture(Match) || Match <- Matches];
        nomatch -> []
    end.

first_capture([]) -> <<>>;
first_capture([<<>> | Rest]) -> first_capture(Rest);
first_capture([First | _]) -> First.

check_link(<<>>, _Root) ->
    ok;
check_link(Link, Root) ->
    case re:run(Link, <<"^(?:[A-Za-z][A-Za-z0-9+.-]*:|/|#|\\?)">>) of
        {match, _} ->
            ok;
        nomatch ->
            [WithoutQuery | _] = binary:split(Link, <<"?">>),
            [Path0 | _] = binary:split(WithoutQuery, <<"#">>),
            Path1 = re:replace(Path0, <<"\\\\([[:punct:]])">>, <<"\\1">>, [
                global, {return, binary}
            ]),
            Path =
                try
                    uri_string:percent_decode(Path1)
                catch
                    _:_ -> fail("Invalid link encoding: ~ts", [Link])
                end,
            require(
                filelib:is_regular(filename:join(Root, binary_to_list(Path))),
                "Relative link does not point to a file: ~ts",
                [Link]
            )
    end.

require(true, _Format, _Args) ->
    ok;
require(false, Format, Args) ->
    fail(Format, Args).

fail(Format, Args) ->
    throw({readme_error, lists:flatten(io_lib:format(Format, Args))}).

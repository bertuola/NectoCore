-module(opendsc_ex_doc_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

strict_wrapper_test_() ->
    {timeout, 300, fun strict_wrapper/0}.

strict_wrapper() ->
    Root = filename:absname(
        filename:join([
            base_dir(),
            "strict-exdoc-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    Source = filename:join(Root, "opendsc_exdoc_subject.erl"),
    ok = filelib:ensure_dir(Source),
    try
        {ok, Script} = file:read_file("scripts/ex_doc_strict.escript"),
        ?assertEqual(nomatch, binary:match(Script, <<"\r\n">>)),
        [_, Body] = binary:split(Script, <<"\n">>),
        Subject = binary:replace(Body, <<"-mode(compile).">>, <<
            "-module(opendsc_exdoc_subject).\n"
            "-export([arguments/1,asset/2,launch/3])."
        >>),
        ok = file:write_file(Source, Subject),
        {ok, M, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
        {module, M} = code:load_binary(M, Source, Beam),
        try
            arguments(M),
            assets(M, Root),
            child(M, Root),
            actual_cli(Root),
            provider(Root)
        after
            code:delete(M),
            code:purge(M)
        end
    after
        remove_tree(Root)
    end.

arguments(M) ->
    Args = [
        "Project with spaces",
        "0.1.0",
        "beams with spaces",
        "--source-ref",
        "v0.1.0",
        "--config",
        "docs.config",
        "--quiet",
        "--output",
        "output with spaces",
        "--paths",
        "first",
        "--paths",
        "second"
    ],
    ?assertEqual(Args ++ ["--warnings-as-errors"], M:arguments(Args)),
    ?assertEqual(
        Args ++ ["-f", "html", "-f", "epub", "--warnings-as-errors"],
        M:arguments(Args ++ ["-f", "html", "-f", "epub"])
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertThrow({ex_doc_error, _}, M:arguments(Bad))
        end,
        [
            [],
            ["--version"],
            ["project", "0.1.0"],
            ["project", "0.1.0", "ebin", "--unsupported"],
            ["project", "0.1.0", "ebin", "--output"],
            ["project", "0.1.0", "ebin", "--quiet", "--quiet"],
            ["project", "0.1.0", "ebin", "--output", "a", "--output", "b"],
            ["project", "0.1.0", "ebin", "--no-warnings-as-errors"],
            ["project", "0.1.0", "ebin", "--warnings-as-errors"],
            ["project", "0.1.0", "ebin", "--config", "--quiet"]
        ]
    ).

assets(M, Root) ->
    Repo = filename:absname("."),
    Real = M:asset(Repo, base_dir()),
    ?assertEqual("ex_doc_otp_28", filename:basename(Real)),
    Config = filename:join([Root, "config", "tooling.lock"]),
    Path = filename:join([
        Root,
        "build",
        "default",
        "plugins",
        "rebar3_ex_doc",
        "priv",
        "ex_doc_otp_28"
    ]),
    ok = filelib:ensure_dir(Config),
    ok = filelib:ensure_dir(Path),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    ok = file:write_file(Config, io_lib:format("~tp.~n", [Lock])),
    ?assertThrow({ex_doc_error, _}, M:asset(Root, filename:join(Root, "build"))),
    ok = file:write_file(Path, <<"tampered">>),
    ?assertThrow({ex_doc_error, _}, M:asset(Root, filename:join(Root, "build"))),
    {ok, _} = file:copy(Real, Path),
    ?assertEqual(filename:absname(Path), M:asset(Root, filename:join(Root, "build"))),
    Doc = maps:get(documentation, Lock),
    lists:foreach(
        fun(Bad) ->
            ok = file:write_file(Config, io_lib:format("~tp.~n", [Lock#{documentation => Bad}])),
            ?assertThrow({ex_doc_error, _}, M:asset(Root, filename:join(Root, "build")))
        end,
        [
            Doc#{selected_asset => "../outside"},
            Doc#{assets => maps:get(assets, Doc) ++ maps:get(assets, Doc)},
            Doc#{selected_asset => "ex_doc_otp_99"},
            Doc#{assets => [#{path => "priv/ex_doc_otp_28", sha256 => "invalid"}]},
            Doc#{
                assets => [#{path => "priv/ex_doc_otp_28", sha256 => lists:duplicate(64, invalid)}]
            },
            Doc#{assets => [#{path => "priv/ex_doc_otp_28"}]},
            Doc#{assets => [#{path => undefined, sha256 => "invalid"}]},
            Doc#{assets => [invalid]},
            Doc#{assets => [invalid | invalid]}
        ]
    ).

child(M, Root) ->
    Child = filename:join(Root, "child with spaces.escript"),
    Result = filename:join(Root, "argv.term"),
    Args = [Result, "literal & ; $(not-a-command)", "two words", "quoted\"value"],
    ok = file:write_file(Child, <<
        "#!/usr/bin/env escript\nmain([File | Args]) -> "
        "ok = file:write_file(File, io_lib:format(\"~tp.~n\",[Args])), "
        "io:put_chars(\"child output\\n\"), halt(7).\n"
    >>),
    Exe = os:find_executable("escript"),
    ?assertEqual(7, M:launch(Exe, [Child | Args], 10000)),
    ?assertEqual({ok, [tl(Args)]}, file:consult(Result)),
    ok = file:write_file(Child, <<"#!/usr/bin/env escript\nmain(_) -> halt(0).\n">>),
    ?assertEqual(0, M:launch(Exe, [Child], 10000)),
    ?assertThrow({ex_doc_error, _}, M:launch(filename:join(Root, "absent.exe"), [], 10000)),
    ok = file:write_file(Child, <<
        "#!/usr/bin/env escript\nmain(_) -> receive after 10000 -> ok end.\n"
    >>),
    ?assertThrow({ex_doc_error, _}, M:launch(Exe, [Child], 100)).

actual_cli(Root) ->
    Ebin = filename:join(Root, "beam files"),
    ok = file:make_dir(Ebin),
    Src = filename:join(Root, "strict_doc_fixture.erl"),
    Config = filename:join(Root, "docs.config"),
    Extra = filename:join(Root, "guide with spaces.md"),
    Output = filename:join(Root, "site with spaces"),
    ok = file:write_file(Src, <<
        "-module(strict_doc_fixture).\n"
        "-moduledoc(\"A documented fixture.\").\n"
        "-export([value/0]).\n"
        "-doc(\"Return a value.\").\nvalue() -> ok.\n"
    >>),
    {ok, strict_doc_fixture} = compile:file(Src, [debug_info, {outdir, Ebin}]),
    ok = file:write_file(filename:join(Ebin, "strict_doc_fixture.app"), <<
        "{application, strict_doc_fixture, [{vsn,\"0.1.0\"},"
        "{modules,[strict_doc_fixture]},{applications,[kernel,stdlib]}]}.\n"
    >>),
    ok = file:write_file(
        Config,
        io_lib:format(
            "{proglang, erlang}.~n{extras, [~tp]}.~n", [list_to_binary(Extra)]
        )
    ),
    Args = [
        "Fixture with spaces",
        "0.1.0",
        Ebin,
        "--config",
        Config,
        "--output",
        Output,
        "--formatter",
        "html"
    ],
    ok = file:write_file(Extra, <<"# Guide\n\nA clean control.\n">>),
    {0, _} = run(Args, []),
    ?assert(filelib:is_regular(filename:join(Output, "index.html"))),
    ok = file:write_file(Extra, <<"# Guide\n\nSee `strict_doc_fixture:absent/0`.\n">>),
    {Status, Details} = run(Args, []),
    ?assertNotEqual(0, Status),
    ?assertEqual(
        {true, Details},
        {binary:match(Details, <<"absent/0">>) =/= nomatch, Details}
    ),
    ?assertNotEqual(nomatch, binary:match(Details, <<"warning">>)),
    {2, _} = run(Args, [{"REBAR_BASE_DIR", filename:join(Root, "absent-base")}]),
    {2, _} = run(Args ++ ["--unsupported"], []).

provider(Root) ->
    Project = filename:join(Root, "provider"),
    Base = filename:join(Project, "_build"),
    ok = filelib:ensure_dir(filename:join([Project, "src", "owner"])),
    lists:foreach(
        fun(Name) ->
            {ok, _} = file:copy(filename:join(Root, Name), filename:join([Project, "src", Name]))
        end,
        ["strict_doc_fixture.erl"]
    ),
    ok = file:write_file(filename:join([Project, "src", "strict_doc_fixture.app.src"]), <<
        "{application,strict_doc_fixture,[{vsn,\"0.1.0\"},"
        "{description,\"Strict documentation control\"},"
        "{modules,[]},{applications,[kernel,stdlib]}]}.\n"
    >>),
    ok = file:write_file(filename:join(Project, "rebar.config"), <<
        "{erl_opts,[debug_info,warnings_as_errors]}.\n"
        "{project_plugins,[{rebar3_ex_doc,\"0.3.0\"}]}.\n"
        "{ex_doc,[{extras,[\"guide.md\"]}]}.\n"
    >>),
    Plugin = filename:join([base_dir(), "default", "plugins", "rebar3_ex_doc"]),
    copy_tree(Plugin, filename:join([Base, "default", "plugins", "rebar3_ex_doc"])),
    Wrapper = filename:join([Project, "scripts", "ex_doc_strict.escript"]),
    Config = filename:join([Project, "config", "tooling.lock"]),
    ok = filelib:ensure_dir(Wrapper),
    ok = filelib:ensure_dir(Config),
    {ok, _} = file:copy("scripts/ex_doc_strict.escript", Wrapper),
    ok = file:change_mode(Wrapper, 8#755),
    {ok, _} = file:copy("config/tooling.lock", Config),
    Guide = filename:join(Project, "guide.md"),
    ok = file:write_file(Guide, <<"# Guide\n\nClean provider control.\n">>),
    {0, Clean} = run_provider(Project, Base, Wrapper),
    ?assertNotEqual(nomatch, binary:match(Clean, <<"Running ex_doc">>)),
    ?assert(filelib:is_regular(filename:join([Project, "doc", "index.html"]))),
    ok = file:write_file(Guide, <<"# Guide\n\nSee `strict_doc_fixture:absent/0`.\n">>),
    {Status, Details} = run_provider(Project, Base, Wrapper),
    ?assertNotEqual(0, Status),
    ?assertNotEqual(nomatch, binary:match(Details, <<"absent/0">>)),
    ?assertNotEqual(nomatch, binary:match(Details, <<"Strict ExDoc child failed">>)),
    ok = file:write_file(Guide, <<"# Guide\n\nRestored clean control.\n">>),
    {0, _} = run_provider(Project, Base, Wrapper).

run_provider(Project, Base, Wrapper) ->
    Rebar = os:find_executable("rebar3"),
    ?assertNotEqual(false, Rebar),
    {Executable, Prefix} =
        case filename:extension(Rebar) of
            ".cmd" -> {os:find_executable("escript"), [filename:rootname(Rebar)]};
            _ -> {Rebar, []}
        end,
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, Prefix ++ ["ex_doc", "--ex_doc", Wrapper, "--formatter", "html"]},
        {cd, Project},
        {env, [{"ERL_FLAGS", "+S 1:1 +A 0"}, {"REBAR_BASE_DIR", Base}]}
    ]),
    collect(Port, [], erlang:monotonic_time(millisecond) + 60000).

copy_tree(From, To) ->
    case filelib:is_dir(From) of
        true ->
            ok = filelib:ensure_dir(filename:join(To, "owner")),
            {ok, Names} = file:list_dir(From),
            lists:foreach(
                fun(Name) ->
                    copy_tree(filename:join(From, Name), filename:join(To, Name))
                end,
                Names
            );
        false ->
            {ok, _} = file:copy(From, To)
    end.

run(Args, Env) ->
    Port = open_port({spawn_executable, os:find_executable("escript")}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [filename:absname("scripts/ex_doc_strict.escript") | Args]},
        {env, [{"ERL_FLAGS", "+S 1:1 +A 0"} | Env]}
    ]),
    collect(Port, [], erlang:monotonic_time(millisecond) + 60000).

collect(Port, Chunks, Deadline) ->
    receive
        {Port, {data, Data}} -> collect(Port, [Data | Chunks], Deadline);
        {Port, {exit_status, Status}} -> {Status, iolist_to_binary(lists:reverse(Chunks))}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        error(exdoc_test_timeout)
    end.

base_dir() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> "_build";
        Base -> Base
    end.

remove_tree(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            {ok, Names} = file:list_dir(Path),
            lists:foreach(fun(Name) -> remove_tree(filename:join(Path, Name)) end, Names),
            ok = file:del_dir(Path);
        {ok, #file_info{type = symlink}} ->
            case file:delete(Path) of
                ok ->
                    ok;
                {error, eperm} ->
                    ?assertMatch({win32, _}, os:type()),
                    ok = file:del_dir(Path)
            end;
        {ok, _} ->
            ok = file:delete(Path);
        {error, enoent} ->
            ok;
        Error ->
            error({exdoc_cleanup, Path, Error})
    end.

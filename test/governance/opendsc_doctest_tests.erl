-module(opendsc_doctest_tests).
-include_lib("eunit/include/eunit.hrl").

native_api_test_() ->
    {timeout, 60, fun native_api/0}.

native_api() ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:absname(
        filename:join([
            Base,
            "doctest-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    ok = filelib:ensure_dir(filename:join(Root, "owner")),
    try
        module_apis(Root),
        file_apis(),
        nonexecution(),
        bounded_execution()
    after
        erase(doctest_module_hit),
        erase(doctest_function_hit),
        erase(doctest_file_hit),
        {ok, Names} = file:list_dir(Root),
        lists:foreach(fun(Name) -> ok = file:delete(filename:join(Root, Name)) end, Names),
        ok = file:del_dir(Root)
    end.

module_apis(Root) ->
    with_module(Root, "runnable.erl.src", doctest_runnable, fun(M) ->
        lists:foreach(
            fun(Run) ->
                erase(doctest_module_hit),
                erase(doctest_function_hit),
                ?assertEqual(ok, Run()),
                ?assertEqual(executed, get(doctest_module_hit)),
                ?assertEqual(executed, get(doctest_function_hit))
            end,
            [
                fun() -> ct_doctest:module(M) end,
                fun() -> ct_doctest:module(M, [{skipped_blocks, 0}, {missing_tests, []}]) end,
                fun() -> ct_doctest:module(M, [], [{skipped_blocks, 0}, {missing_tests, []}]) end
            ]
        ),
        ?assertError(
            {missing_tests_mismatch, [{missing, []}, {stale, [{value, 0}]}, {invalid, []}]},
            ct_doctest:module(M, [{missing_tests, [{value, 0}]}])
        ),
        ?assertError(
            {missing_tests_mismatch, [{missing, []}, {stale, []}, {invalid, [{absent, 0}]}]},
            ct_doctest:module(M, [{missing_tests, [{absent, 0}]}])
        ),
        ?assertError(
            {unexpected_skipped_blocks, 1, 0},
            ct_doctest:module(M, [{skipped_blocks, 1}])
        ),
        erase(doctest_module_hit),
        erase(doctest_function_hit),
        ?assertEqual(ok, ct_doctest:module(M, [{skip_tests, [moduledoc]}])),
        ?assertEqual(undefined, get(doctest_module_hit)),
        ?assertEqual(executed, get(doctest_function_hit)),
        ?assertError(
            {skipped_tests_mismatch, {function, absent, 0}},
            ct_doctest:module(M, [{skip_tests, [{function, absent, 0}]}])
        )
    end),
    with_module(Root, "bindings.erl.src", doctest_bindings, fun(M) ->
        ?assertEqual(
            ok,
            ct_doctest:module(
                M,
                [{moduledoc, #{'Prebound' => hello}}],
                [{skipped_blocks, 0}, {missing_tests, []}]
            )
        ),
        ?assertError({1, errors}, ct_doctest:module(M))
    end),
    with_module(Root, "missing.erl.src", doctest_missing, fun(M) ->
        ?assertEqual({comment, "1 functions lack tests"}, ct_doctest:module(M)),
        ?assertError(
            {missing_tests_mismatch, [{missing, [{value, 0}]}, {stale, []}, {invalid, []}]},
            ct_doctest:module(M, [{missing_tests, []}])
        ),
        ?assertEqual(ok, ct_doctest:module(M, [{missing_tests, [{value, 0}]}]))
    end),
    with_module(Root, "wrong.erl.src", doctest_wrong, fun(M) ->
        ?assertError({1, errors}, ct_doctest:module(M))
    end).

file_apis() ->
    Path = fixture("runnable.md"),
    lists:foreach(
        fun(Run) ->
            erase(doctest_file_hit),
            ?assertEqual(ok, Run()),
            ?assertEqual(executed, get(doctest_file_hit))
        end,
        [
            fun() -> ct_doctest:file(Path) end,
            fun() -> ct_doctest:file(Path, [{skipped_blocks, 0}]) end,
            fun() -> ct_doctest:file(Path, [], [{skipped_blocks, 0}]) end
        ]
    ),
    ?assertEqual(
        ok,
        ct_doctest:file(
            fixture("bindings.md"),
            #{'Prebound' => hello},
            [{skipped_blocks, 0}]
        )
    ),
    ?assertError({1, errors}, ct_doctest:file(fixture("bindings.md"))),
    ?assertError({1, errors}, ct_doctest:file(fixture("wrong.md"))),
    ?assertError({1, errors}, ct_doctest:file(fixture("numbering.md"))),
    ?assertEqual({error, enoent}, ct_doctest:file(fixture("absent.md"))).

nonexecution() ->
    ?assertEqual(ok, ct_doctest:file(fixture("skipped.md"), [{skipped_blocks, 1}])),
    ?assertError(
        {unexpected_skipped_blocks, 0, 1},
        ct_doctest:file(fixture("skipped.md"), [{skipped_blocks, 0}])
    ),
    ?assertError(
        {unexpected_skipped_blocks, 1, 0},
        ct_doctest:file(fixture("runnable.md"), [{skipped_blocks, 1}])
    ),
    erase(doctest_file_hit),
    ?assertEqual(ok, ct_doctest:file(fixture("comment-only.md"))),
    ?assertEqual(undefined, get(doctest_file_hit)),
    ?assertError(
        {unexpected_skipped_blocks, 0, 1},
        ct_doctest:file(fixture("comment-only.md"), [{skipped_blocks, 0}])
    ),
    ?assertEqual(ok, ct_doctest:file(fixture("empty.md"), [{skipped_blocks, 0}])),
    ?assertEqual(undefined, get(doctest_file_hit)).

bounded_execution() ->
    Parent = self(),
    {Pid, Ref} = spawn_monitor(fun() ->
        ct_doctest:file(fixture("timeout.md"), #{'Parent' => Parent}, [{skipped_blocks, 0}])
    end),
    try
        receive
            {doctest_started, Pid} -> ok;
            {'DOWN', Ref, process, Pid, Reason} -> error({unexpected_doctest_completion, Reason})
        after 1000 -> error(doctest_worker_start_timeout)
        end,
        receive
            {'DOWN', Ref, process, Pid, Completed} ->
                error({unexpected_doctest_completion, Completed})
        after 100 -> ok
        end
    after
        case is_process_alive(Pid) of
            true ->
                exit(Pid, kill),
                receive
                    {'DOWN', Ref, process, Pid, _} -> ok
                after 1000 -> error(doctest_worker_cleanup_timeout)
                end;
            false ->
                erlang:demonitor(Ref, [flush])
        end
    end.

with_module(Root, Name, Module, Fun) ->
    Source = filename:join(Root, atom_to_list(Module) ++ ".erl"),
    {ok, _} = file:copy(fixture(Name), Source),
    {ok, Module, Beam} = compile:file(Source, [binary, debug_info, return_errors]),
    ?assertMatch({ok, _}, beam_lib:chunks(Beam, ["Docs"])),
    BeamPath = filename:join(Root, atom_to_list(Module) ++ ".beam"),
    ok = file:write_file(BeamPath, Beam),
    {module, Module} = code:load_binary(Module, BeamPath, Beam),
    try
        Fun(Module)
    after
        code:delete(Module),
        code:purge(Module)
    end.

fixture(Name) ->
    filename:absname(filename:join(["test", "fixtures", "doctest", Name])).

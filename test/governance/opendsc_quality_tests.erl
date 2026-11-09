-module(opendsc_quality_tests).
-include_lib("eunit/include/eunit.hrl").

quality_regressions_test_() ->
    {timeout, 60, fun quality_regressions/0}.

quality_regressions() ->
    compile_warning_is_error(),
    with_xref(fun xref_regressions/1).

formatter_rejects_unformatted_fixture_test() ->
    {ok, Source} = file:read_file(fixture("formatter_bad.erl.src")),
    {ok, Formatted, []} = erlfmt:format_string(binary_to_list(Source), []),
    ?assertNotEqual(Source, unicode:characters_to_binary(Formatted)).

compile_warning_is_error() ->
    Root = temporary_root(),
    try
        lists:foreach(
            fun(Name) -> assert_warning_fixture_fails(Name, Root) end,
            [
                "warning_as_error.erl.src",
                "deprecated_catch.erl.src",
                "export_var_subexpr.erl.src",
                "obsolete_bool_op.erl.src",
                "match_alias_pats.erl.src",
                "obsolete_guard.erl.src"
            ]
        )
    after
        remove_tree(Root)
    end,
    ?assertNot(filelib:is_dir(Root)).

assert_warning_fixture_fails(Name, Root) ->
    Source = filename:join(Root, filename:basename(Name, ".src")),
    ok = filelib:ensure_dir(Source),
    {ok, _} = file:copy(fixture(Name), Source),
    Result = compile:file(Source, [
        binary,
        warnings_as_errors,
        warn_obsolete_bool_op,
        return_errors,
        return_warnings
    ]),
    case Result of
        {error, Errors, Warnings} when Errors =/= [] orelse Warnings =/= [] ->
            assert_warning_diagnostic(Name, Errors ++ Warnings);
        _ ->
            error({expected_warning_fixture_to_fail, Name, Result})
    end.

assert_warning_diagnostic(Name, Diagnostics) ->
    Matched = lists:any(
        fun({_File, Warnings}) ->
            lists:any(
                fun
                    ({_Location, erl_lint, Diagnostic}) ->
                        matches_warning(Name, Diagnostic);
                    (_) ->
                        false
                end,
                Warnings
            )
        end,
        Diagnostics
    ),
    case Matched of
        true -> ok;
        false -> error({expected_warning_diagnostic, Name, Diagnostics})
    end.

matches_warning("warning_as_error.erl.src", {unused_var, 'Unused'}) -> true;
matches_warning("deprecated_catch.erl.src", deprecated_catch) -> true;
matches_warning("export_var_subexpr.erl.src", {export_var_subexpr, 'AllOpts', {call, _}}) -> true;
matches_warning("obsolete_bool_op.erl.src", {obsolete_bool_op, _, _}) -> true;
matches_warning("match_alias_pats.erl.src", match_alias_pats) -> true;
matches_warning("obsolete_guard.erl.src", {obsolete_guard, {list, 1}}) -> true;
matches_warning(_, _) -> false.

xref_regressions(Xref) ->
    Root = temporary_root(),
    TargetDir = filename:join(Root, "quality_xref_target"),
    CallerDir = filename:join(Root, "quality_xref_caller"),
    TargetEbin = filename:join(TargetDir, "ebin"),
    CallerEbin = filename:join(CallerDir, "ebin"),
    ok = filelib:ensure_dir(filename:join(TargetEbin, "placeholder")),
    ok = filelib:ensure_dir(filename:join(CallerEbin, "placeholder")),
    try
        compile_fixture("xref_target.erl.src", TargetEbin),
        compile_fixture("xref_caller.erl.src", CallerEbin),
        {ok, xref_target} = xref:add_application(
            Xref,
            TargetDir,
            [{name, xref_target}, {warnings, false}]
        ),
        {ok, xref_caller} = xref:add_application(
            Xref,
            CallerDir,
            [{name, xref_caller}, {warnings, false}]
        ),
        assert_call(Xref, undefined_function_calls, xref_missing, absent),
        assert_call(Xref, deprecated_function_calls, xref_target, deprecated),
        assert_call(Xref, unsafe_function_calls, xref_target, unsafe),
        assert_call(Xref, undocumented_function_calls, xref_target, undocumented)
    after
        remove_tree(Root)
    end,
    ?assertNot(filelib:is_dir(Root)).

assert_call(Xref, Analysis, TargetModule, TargetFunction) ->
    {ok, Calls} = xref:analyze(Xref, Analysis),
    Expected = {{xref_caller, run, 0}, {TargetModule, TargetFunction, 0}},
    case lists:member(Expected, Calls) of
        true -> ok;
        false -> error({missing_xref_regression_call, Analysis, Expected, Calls})
    end.

compile_fixture(Name, Ebin) ->
    Source = filename:join(Ebin, filename:basename(Name, ".src")),
    {ok, _} = file:copy(fixture(Name), Source),
    case
        compile:file(Source, [
            debug_info,
            {outdir, Ebin},
            warnings_as_errors,
            return_errors,
            return_warnings
        ])
    of
        {ok, Module} ->
            ?assert(filelib:is_regular(filename:join(Ebin, atom_to_list(Module) ++ ".beam")));
        {ok, Module, _Warnings} ->
            ?assert(filelib:is_regular(filename:join(Ebin, atom_to_list(Module) ++ ".beam")));
        Other ->
            error({quality_fixture_compile_failed, Name, Other})
    end.

with_xref(Fun) ->
    {ok, Xref} = xref:start([{xref_mode, functions}]),
    try
        Fun(Xref)
    after
        stopped = xref:stop(Xref)
    end.

temporary_root() ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    filename:absname(
        filename:join([
            Base,
            "quality-regressions",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ).

fixture(Name) ->
    filename:absname(filename:join(["test", "fixtures", "quality", Name])).

remove_tree(Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:foreach(
                fun(Name) ->
                    Child = filename:join(Path, Name),
                    case filelib:is_dir(Child) of
                        true -> remove_tree(Child);
                        false -> ok = file:delete(Child)
                    end
                end,
                Names
            ),
            ok = file:del_dir(Path);
        {error, enoent} ->
            ok
    end.

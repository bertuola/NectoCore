-module(opendsc_alarm_roots_tests).
-include_lib("eunit/include/eunit.hrl").

release_root_covers_bundled_application_test() ->
    Root = filename:absname("release-root"),
    App = filename:join([Root, "lib", "opendsc-1"]),
    ?assertEqual({ok, [Root]}, necto_alarm_roots:derive_test(Root, App)).

dotdot_cannot_impersonate_bundled_application_test() ->
    Root = filename:absname("runtime-root"),
    App = filename:join([Root, "..", "outside", "opendsc"]),
    ?assertEqual(
        {error, application_root_unverified},
        necto_alarm_roots:derive_test(Root, App)
    ).

protected_error_branches_test() ->
    ?assertEqual(
        {error, application_root_unverified},
        necto_alarm_roots:protected_test({unix, linux}, {error, bad_name}, "/otp")
    ),
    ?assertEqual(
        {error, unsupported_platform},
        necto_alarm_roots:protected_test({win32, nt}, "/app", "/otp")
    ).

validate_history_error_propagation_test() ->
    ?assertEqual(
        {error, invalid_path},
        necto_alarm_roots:validate_history_test("relative", {ok, ["/"]})
    ),
    ?assertEqual(
        {error, unsupported_platform},
        necto_alarm_roots:validate_history_test("/tmp/history", {error, unsupported_platform})
    ).

runtime_roots_are_derived_on_linux_test_() ->
    case os:type() of
        {unix, linux} ->
            fun() ->
                opendsc_alarm_disk_test_support:with_application(fun() ->
                    {ok, [Otp | _]} = necto_alarm_roots:protected(),
                    ?assertEqual(filename:absname(code:root_dir()), Otp)
                end)
            end;
        _ ->
            []
    end.

development_root_requires_project_markers_test() ->
    Temp =
        case os:type() of
            {win32, _} -> os:getenv("TEMP");
            _ -> "/tmp"
        end,
    Root = filename:absname(
        filename:join([
            Temp, "opendsc-alarm-roots-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    Project = filename:join(Root, "project"),
    Otp = filename:join(Root, "otp"),
    App = filename:join([Project, "_build", "default", "lib", "opendsc"]),
    Config = filename:join(Project, "rebar.config"),
    Apps = filename:join(Project, "apps"),
    Core = filename:join(Apps, "core"),
    Source = filename:join([Project, "src", "opendsc.app.src"]),
    Nested = filename:join(Project, "nested"),
    NestedApp = filename:join([Nested, "_build", "default", "lib", "app"]),
    NestedConfig = filename:join(Nested, "rebar.config"),
    NestedCore = filename:join([Nested, "apps", "core"]),
    ok = filelib:ensure_dir(filename:join(App, "placeholder")),
    ok = filelib:ensure_dir(filename:join(Otp, "placeholder")),
    ok = file:make_dir(Apps),
    try
        ?assertEqual(
            {error, application_root_unverified}, necto_alarm_roots:derive_test(Otp, App)
        ),
        ok = file:write_file(Config, <<>>),
        ?assertEqual(
            {error, application_root_unverified}, necto_alarm_roots:derive_test(Otp, App)
        ),
        ok = filelib:ensure_dir(Source),
        ok = file:write_file(Source, <<>>),
        ?assertEqual(
            {error, application_root_unverified}, necto_alarm_roots:derive_test(Otp, App)
        ),
        ok = file:delete(Source),
        ok = file:del_dir(filename:dirname(Source)),
        ok = file:write_file(Core, <<>>),
        ?assertEqual(
            {error, application_root_unverified}, necto_alarm_roots:derive_test(Otp, App)
        ),
        ok = file:delete(Core),
        ok = file:make_dir(Core),
        ok = file:delete(Config),
        ?assertEqual(
            {error, application_root_unverified}, necto_alarm_roots:derive_test(Otp, App)
        ),
        ok = file:make_dir(Config),
        ?assertEqual(
            {error, application_root_unverified}, necto_alarm_roots:derive_test(Otp, App)
        ),
        ok = file:del_dir(Config),
        ok = file:write_file(Config, <<>>),
        ?assertEqual({ok, [Otp, Project]}, necto_alarm_roots:derive_test(Otp, App)),
        ok = filelib:ensure_dir(filename:join(NestedApp, "placeholder")),
        ok = filelib:ensure_dir(filename:join(NestedCore, "placeholder")),
        ok = file:write_file(NestedConfig, <<>>),
        ?assertEqual({ok, [Otp, Nested]}, necto_alarm_roots:derive_test(Otp, NestedApp)),
        ok = file:delete(NestedConfig),
        ok = file:del_dir(NestedCore),
        ok = file:del_dir(filename:dirname(NestedCore)),
        ok = file:del_dir(NestedApp),
        ok = file:del_dir(filename:dirname(NestedApp)),
        ok = file:del_dir(filename:dirname(filename:dirname(NestedApp))),
        ok = file:del_dir(filename:join(Nested, "_build")),
        ok = file:del_dir(Nested),
        ?assertEqual({ok, [Otp, Project]}, necto_alarm_roots:derive_test(Otp, App))
    after
        _ = file:delete(Source),
        _ = file:delete(Config),
        _ = file:del_dir(filename:join(Project, "src")),
        _ = file:del_dir(Core),
        ok = file:del_dir(Apps),
        ok = file:del_dir(App),
        ok = file:del_dir(filename:dirname(App)),
        ok = file:del_dir(filename:dirname(filename:dirname(App))),
        ok = file:del_dir(filename:join(Project, "_build")),
        ok = file:del_dir(Project),
        ok = file:del_dir(Otp),
        ok = file:del_dir(Root)
    end.

linux_rejects_both_runtime_and_project_history_test_() ->
    case os:type() of
        {unix, linux} -> fun reject_protected_history/0;
        _ -> []
    end.

linux_supervisor_rejects_history_inside_development_project_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 15, fun supervisor_rejects_project_history/0};
        _ -> []
    end.

supervisor_rejects_project_history() ->
    Root = filename:join(
        "/tmp", "opendsc-alarm-root-vm-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    Project = filename:join(Root, "project"),
    App = filename:join([Project, "_build", "test", "lib", "opendsc"]),
    Ebin = filename:join(App, "ebin"),
    State = filename:join(Project, "state"),
    Config = filename:join(Project, "rebar.config"),
    Core = filename:join([Project, "apps", "core"]),
    AppFile = filename:join(Ebin, "opendsc.app"),
    History = filename:join(State, "history"),
    ok = filelib:ensure_dir(AppFile),
    ok = filelib:ensure_dir(filename:join(Core, "placeholder")),
    ok = filelib:ensure_dir(filename:join(State, "placeholder")),
    ok = file:change_mode(Root, 8#700),
    ok = file:change_mode(Project, 8#700),
    ok = file:change_mode(State, 8#700),
    ok = file:write_file(Config, <<>>),
    ok = file:write_file(AppFile, <<"{application, opendsc, [{vsn, \"1\"}]}.\n">>),
    try
        Erl = os:find_executable("erl"),
        BeamDir = code:lib_dir(opendsc) ++ "/ebin", CoreEbin = code:lib_dir(necto_core) ++ "/ebin",
        LogEbin = code:lib_dir(necto_log) ++ "/ebin",
        Eval =
            "C=#{alarm_history_limit=>10,alarm_history_disk_limit=>10,"
            "alarm_history_path=>os:getenv(\"F5_TEST_HISTORY\"),"
            "alarm_history_release_root=>code:root_dir()},"
            "R=necto_alarm_sup:start_link(C,[]),"
            "case {R,whereis(necto_alarm_sup),whereis(necto_alarm_store)} of "
            "{{error,{protected_roots_invalid,inside_release}},undefined,undefined}->halt(0);"
            "Other->io:format(\"~p~n\",[Other]),halt(1) end.",
        Port = open_port(
            {spawn_executable, Erl},
            [
                {args, ["-noshell", "-pa", BeamDir, "-pa", CoreEbin, "-pa", LogEbin, "-pa", Ebin, "-eval", Eval]},
                {env, [{"F5_TEST_HISTORY", History}]},
                binary,
                exit_status
            ]
        ),
        ?assertEqual(<<>>, vm_output(Port, <<>>)),
        ?assertNot(filelib:is_regular(History)),
        ?assertNot(filelib:is_regular(filename:join(State, ".opendsc-disk-sample.lock")))
    after
        ok = file:delete(AppFile),
        ok = file:delete(Config),
        ok = file:del_dir(Ebin),
        ok = file:del_dir(App),
        ok = file:del_dir(filename:dirname(App)),
        ok = file:del_dir(filename:dirname(filename:dirname(App))),
        ok = file:del_dir(filename:join(Project, "_build")),
        ok = file:del_dir(Core),
        ok = file:del_dir(filename:dirname(Core)),
        ok = file:del_dir(State),
        ok = file:del_dir(Project),
        ok = file:del_dir(Root)
    end.

vm_output(Port, Output) ->
    receive
        {Port, {data, Data}} -> vm_output(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, 0}} -> Output;
        {Port, {exit_status, Status}} -> error({vm_failed, Status, Output})
    after 10000 ->
        error(vm_timeout)
    end.

reject_protected_history() ->
    Root = filename:join(
        "/tmp", "opendsc-alarm-root-check-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    Otp = filename:join(Root, "otp"),
    Project = filename:join(Root, "project"),
    OtpState = filename:join(Otp, "state"),
    ProjectState = filename:join(Project, "state"),
    External = filename:join(Root, "external"),
    ok = filelib:ensure_dir(filename:join(OtpState, "placeholder")),
    ok = filelib:ensure_dir(filename:join(ProjectState, "placeholder")),
    ok = filelib:ensure_dir(filename:join(External, "placeholder")),
    ok = file:change_mode(Root, 8#700),
    ok = file:change_mode(Otp, 8#700),
    ok = file:change_mode(Project, 8#700),
    ok = file:change_mode(OtpState, 8#700),
    ok = file:change_mode(ProjectState, 8#700),
    ok = file:change_mode(External, 8#700),
    try
        ?assertEqual(
            {error, inside_release},
            necto_alarm_roots:validate_test(filename:join(OtpState, "history"), [Otp, Project])
        ),
        ?assertEqual(
            {error, inside_release},
            necto_alarm_roots:validate_test(filename:join(ProjectState, "history"), [Otp, Project])
        ),
        ?assertEqual(
            ok,
            necto_alarm_roots:validate_test(filename:join(External, "history"), [Otp, Project])
        )
    after
        ok = file:del_dir(OtpState),
        ok = file:del_dir(ProjectState),
        ok = file:del_dir(External),
        ok = file:del_dir(Otp),
        ok = file:del_dir(Project),
        ok = file:del_dir(Root)
    end.

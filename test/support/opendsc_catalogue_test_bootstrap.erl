-module(opendsc_catalogue_test_bootstrap).
-export([run/2, generator/2, probe/0, ct_setup/0, ct_cleanup/1]).

run(Module, Test) ->
    State = setup(Module),
    try
        Test()
    after
        cleanup(State)
    end.

generator(Module, Generator) ->
    {setup, fun() -> setup(Module) end, fun cleanup/1, fun(_) -> Generator() end}.

probe() ->
    _ = setup(probe),
    ok.

ct_setup() ->
    setup(ct).

ct_cleanup(State) ->
    cleanup(State).

setup(Module) ->
    Previous = necto_core_log:registered_snapshot(),
    Environments = [{App, application:get_all_env(App)} || App <- [opendsc, opendsc_diameter]],
    Apps =
        try
            load_apps([opendsc, opendsc_diameter], [])
        catch
            LoadClass:LoadReason:LoadStack ->
                lists:foreach(fun restore_environment/1, Environments),
                erlang:raise(LoadClass, LoadReason, LoadStack)
        end,
    Flags = os:getenv("ERL_AFLAGS"),
    try
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        {ok, S1} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, S2} = necto_catalogue_staging:submit(S1, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(S2),
        {ok, Events} = necto_core_log:build_table(Stage),
        ok = necto_core_log:publish_table(Stage, Events),
        configure_probe_path(Module, Flags),
        #{snapshot => Previous, applications => Apps, flags => Flags, environments => Environments}
    catch
        Class:Reason:Stack ->
            cleanup(#{
                snapshot => Previous,
                applications => Apps,
                flags => Flags,
                environments => Environments
            }),
            erlang:raise(Class, Reason, Stack)
    end.

load(App) ->
    case application:load(App) of
        ok -> loaded;
        {error, {already_loaded, App}} -> already_loaded
    end.

load_apps([], Loaded) ->
    lists:reverse(Loaded);
load_apps([App | Rest], Loaded) ->
    Status =
        try
            load(App)
        catch
            Class:Reason:Stack ->
                unload_apps(Loaded),
                erlang:raise(Class, Reason, Stack)
        end,
    load_apps(Rest, [{App, Status} | Loaded]).

configure_probe_path(Module, Previous) when
    Module =:= opendsc_alarm_log_tests;
    Module =:= opendsc_alarm_disk_service_tests;
    Module =:= opendsc_alarm_store_history_tests
->
    Support = filename:dirname(code:which(?MODULE)),
    Platform = filename:join(code:lib_dir(opendsc), "ebin"),
    Diameter = filename:join(code:lib_dir(opendsc_diameter), "ebin"),
    Core = filename:join(code:lib_dir(necto_core), "ebin"),
    Logging = filename:join(code:lib_dir(necto_log), "ebin"),
    Flags =
        case Previous of
            false -> "";
            Value -> Value
        end,
    Bootstrap =
        case Module of
            opendsc_alarm_log_tests -> "";
            _ -> " -s opendsc_catalogue_test_bootstrap probe"
        end,
    true = os:putenv(
        "ERL_AFLAGS",
        Flags ++ " -pa " ++ quoted(Support) ++ " " ++ quoted(Platform) ++ " " ++
            quoted(Diameter) ++ " " ++ quoted(Core) ++ " " ++ quoted(Logging) ++ Bootstrap
    ),
    ok;
configure_probe_path(_, _) ->
    ok.

quoted(Path) ->
    [
        $"
        | lists:flatmap(
            fun
                ($") -> "\\\"";
                ($\\) -> "\\\\";
                (C) -> [C]
            end,
            Path
        )
    ] ++ [$"].

cleanup(#{
    snapshot := Snapshot, applications := Apps, flags := Flags, environments := Environments
}) ->
    case Snapshot of
        {ok, #{staging := Staging, events := Events}} ->
            ok = necto_core_log:publish_table(Staging, Events);
        {error, not_registered} ->
            ok = necto_core_log:clear_table()
    end,
    case Flags of
        false -> true = os:unsetenv("ERL_AFLAGS");
        _ -> true = os:putenv("ERL_AFLAGS", Flags)
    end,
    unload_apps(lists:reverse(Apps)),
    lists:foreach(fun restore_environment/1, Environments).

unload_apps(Apps) ->
    lists:foreach(
        fun
            ({App, loaded}) -> ok = application:unload(App);
            ({_, already_loaded}) -> ok
        end,
        Apps
    ).

restore_environment({App, Before}) ->
    lists:foreach(
        fun({Key, _}) -> ok = application:unset_env(App, Key) end,
        application:get_all_env(App)
    ),
    lists:foreach(fun({Key, Value}) -> ok = application:set_env(App, Key, Value) end, Before).

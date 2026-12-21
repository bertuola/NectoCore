-module(opendsc_release_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("kernel/include/file.hrl").

-export([
    suite/0,
    all/0,
    migration_failure_rolls_back_release_and_configuration/1,
    startup_failure_rolls_back_release_and_configuration/1,
    successful_upgrade_waits_for_readiness/1,
    explicit_rollback_restores_exact_configuration/1,
    external_file_mappings_survive_until_rollback/1,
    management_application_follows_core/1,
    declared_logging_runtime/1
]).

suite() ->
    [{timetrap, {seconds, 30}}].

all() ->
    [
        migration_failure_rolls_back_release_and_configuration,
        startup_failure_rolls_back_release_and_configuration,
        successful_upgrade_waits_for_readiness,
        explicit_rollback_restores_exact_configuration,
        external_file_mappings_survive_until_rollback,
        management_application_follows_core,
        declared_logging_runtime
    ].

declared_logging_runtime(Config) ->
    Root = filename:join(?config(priv_dir, Config), "declared-logging-runtime"),
    ok = file:make_dir(Root),
    Apps = dependency_closure([opendsc], []),
    OtpLib = filename:join(code:root_dir(), "lib") ++ "/",
    EbinPaths = [
        copy_ebin(App, Directory, Root)
     || {App, Directory} <- Apps,
        not lists:prefix(OtpLib, Directory)
    ],
    Eval =
        "case {application:load(necto_core), code:which(necto_log_catalogue)} of "
        "{ok, Path} when is_list(Path) -> "
        "{ok, Cwd} = file:get_cwd(), "
        "case lists:prefix(Cwd ++ \"/\", filename:absname(Path)) of "
        "true -> halt(0); false -> io:format(\"~tp ~tp\", [Path, Cwd]), halt(2) end; "
        "_ -> halt(3) end.",
    Erl = filename:join([code:root_dir(), "bin", "erl"]),
    Args = ["-noshell", "-pa"] ++ EbinPaths ++ ["-eval", Eval],
    Port = open_port({spawn_executable, Erl}, [
        binary,
        exit_status,
        use_stdio,
        stderr_to_stdout,
        {cd, Root},
        {env, [{"ERL_LIBS", false}, {"ERL_AFLAGS", false}, {"ERL_ZFLAGS", false}]},
        {args, Args}
    ]),
    {Status, Output} = collect_port(Port, <<>>),
    ?assertEqual({0, <<>>}, {Status, Output}).

dependency_closure([], Seen) ->
    Seen;
dependency_closure([App | Rest], Seen) ->
    case lists:keymember(App, 1, Seen) of
        true ->
            dependency_closure(Rest, Seen);
        false ->
            AppFile = code:where_is_file(atom_to_list(App) ++ ".app"),
            true = is_list(AppFile),
            Properties =
                case file:consult(AppFile) of
                    {ok, [{application, App, LoadedProperties}]} -> LoadedProperties;
                    Error -> error({application_manifest_unavailable, App, AppFile, Error})
                end,
            Required = proplists:get_value(applications, Properties, []),
            Included = proplists:get_value(included_applications, Properties, []),
            Directory = filename:dirname(filename:dirname(AppFile)),
            dependency_closure(Required ++ Included ++ Rest, [{App, Directory} | Seen])
    end.

copy_ebin(App, Directory, Root) ->
    Source = filename:join(Directory, "ebin"),
    Destination = filename:join([Root, atom_to_list(App), "ebin"]),
    ok = filelib:ensure_dir(filename:join(Destination, "placeholder")),
    {ok, Files} = file:list_dir(Source),
    lists:foreach(
        fun(File) ->
            {ok, _} = file:copy(filename:join(Source, File), filename:join(Destination, File))
        end,
        Files
    ),
    Destination.

management_application_follows_core(_Config) ->
    Root = opendsc_config_test_support:repository_root(),
    {ok, Terms} = file:consult(filename:join(Root, "rebar.config")),
    Relx = proplists:get_value(relx, Terms),
    {release, {opendsc, _Version}, Applications} = lists:keyfind(release, 1, Relx),
    {BeforeCore, [opendsc | AfterCore]} = lists:splitwith(
        fun(Application) -> Application =/= opendsc end, Applications
    ),
    ?assertEqual(1, length([Application || Application <- Applications, Application =:= opendsc])),
    ?assertNot(lists:member(opendsc_management, BeforeCore)),
    ?assert(lists:member(opendsc_management, AfterCore)).

migration_failure_rolls_back_release_and_configuration(_Config) ->
    with_fixture(fun(Fixture) ->
        write_migrator(Fixture, "exit 1\n"),
        {Status, Output} = upgrade(Fixture),
        ?assertEqual(1, Status),
        ?assertMatch({_, _}, binary:match(Output, <<"configuration migration failed">>)),
        assert_rollback(Fixture, <<"node.upgrade_completed">>)
    end).

startup_failure_rolls_back_release_and_configuration(_Config) ->
    with_fixture(fun(Fixture) ->
        write_migrator(Fixture, "printf 'migrated' >\"$CONFIG_FILE\"\n"),
        Env = [{"FAIL_FIRST_START", "1"} | maps:get(env, Fixture)],
        {Status, Output} = run_script(Fixture, upgrade_args(Fixture), Env),
        ?assertEqual(1, Status),
        ?assertMatch({_, _}, binary:match(Output, <<"did not become ready">>)),
        assert_rollback(Fixture, <<"node.upgrade_completed">>)
    end).

successful_upgrade_waits_for_readiness(_Config) ->
    with_fixture(fun(Fixture) ->
        write_migrator(Fixture, "printf 'migrated' >\"$CONFIG_FILE\"\n"),
        {Status, Output} = upgrade(Fixture),
        ?assertEqual(0, Status),
        ?assertMatch({_, _}, binary:match(Output, <<"Upgrade ready">>)),
        ?assertEqual(maps:get(new_release, Fixture), read_link(maps:get(current_link, Fixture))),
        ?assertEqual(<<"migrated">>, read_file(maps:get(config_file, Fixture))),
        ?assertEqual(8#600, file_mode(maps:get(state_file, Fixture))),
        assert_events_in_order(Fixture, [
            <<"node.upgrade_started">>,
            <<"node.upgrade_completed">>
        ])
    end).

explicit_rollback_restores_exact_configuration(_Config) ->
    with_fixture(fun(Fixture) ->
        write_migrator(Fixture, "printf 'migrated' >\"$CONFIG_FILE\"\n"),
        {0, _Output} = upgrade(Fixture),
        {Status, Output} = run_script(Fixture, [
            "rollback",
            maps:get(current_link, Fixture),
            maps:get(state_file, Fixture)
        ]),
        ?assertEqual(0, Status),
        ?assertMatch({_, _}, binary:match(Output, <<"restored configuration">>)),
        assert_rollback(Fixture, <<"node.rollback_performed">>)
    end).

external_file_mappings_survive_until_rollback(_Config) ->
    with_fixture(fun(Fixture) ->
        write_migrator(Fixture, "printf 'migrated' >\"$CONFIG_FILE\"\n"),
        ExternalPath = maps:get(external_file, Fixture),
        ok = file:write_file(ExternalPath, <<"certificate">>),
        {0, _Output} = run_script(
            Fixture,
            upgrade_args(Fixture) ++ ["--external", "external/server.pem=" ++ ExternalPath]
        ),
        {0, _RollbackOutput} = run_script(Fixture, [
            "rollback",
            maps:get(current_link, Fixture),
            maps:get(state_file, Fixture)
        ]),
        Args = read_file(maps:get(cli_args_file, Fixture)),
        ?assertEqual(
            2,
            length(binary:matches(Args, <<"external/server.pem=", (list_to_binary(ExternalPath))/binary>>))
        )
    end).

assert_rollback(Fixture, ExpectedEvent) ->
    ?assertEqual(maps:get(old_release, Fixture), read_link(maps:get(current_link, Fixture))),
    ?assertEqual(<<"original-config">>, read_file(maps:get(config_file, Fixture))),
    ?assert(filelib:is_file(maps:get(state_file, Fixture))),
    assert_event(Fixture, ExpectedEvent),
    assert_event(Fixture, <<"node.rollback_performed">>),
    case ExpectedEvent of
        <<"node.upgrade_completed">> ->
            assert_events_in_order(Fixture, [
                <<"node.upgrade_started">>,
                <<"node.rollback_performed">>,
                <<"node.upgrade_completed">>
            ]);
        <<"node.rollback_performed">> ->
            assert_events_in_order(Fixture, [
                <<"node.upgrade_started">>,
                <<"node.upgrade_completed">>,
                <<"node.rollback_performed">>
            ])
    end.

upgrade(Fixture) ->
    run_script(Fixture, upgrade_args(Fixture)).

upgrade_args(Fixture) ->
    [
        "upgrade",
        maps:get(current_link, Fixture),
        maps:get(new_release, Fixture),
        maps:get(state_file, Fixture),
        maps:get(backup_file, Fixture),
        maps:get(key_file, Fixture),
        maps:get(migrator, Fixture),
        "opendsc-test.service"
    ].

with_fixture(Fun) ->
    Base = filename:join(
        "/tmp",
        "f11-release-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8)))
    ),
    ok = file:make_dir(Base),
    ok = file:change_mode(Base, 8#700),
    try
        OldRelease = filename:join(Base, "releases/0.1.0"),
        NewRelease = filename:join(Base, "releases/0.2.0"),
        CurrentLink = filename:join(Base, "current"),
        ConfigFile = filename:join(Base, "operational.json"),
        OriginalConfig = filename:join(Base, "original.json"),
        StateDirectory = filename:join(Base, "state"),
        BackupDirectory = filename:join(Base, "backups"),
        BinDirectory = filename:join(Base, "fake-bin"),
        ActiveFile = filename:join(Base, "service-active"),
        EventFile = filename:join(Base, "events"),
        CliArgsFile = filename:join(Base, "cli-args"),
        ExternalFile = filename:join(Base, "server.pem"),
        StateFile = filename:join(StateDirectory, "release.state"),
        BackupFile = filename:join(BackupDirectory, "pre-upgrade.bak"),
        KeyFile = filename:join(Base, "backup.key"),
        Migrator = filename:join(Base, "migrate.sh"),
        ensure_dir(filename:join(OldRelease, "bin")),
        ensure_dir(filename:join(OldRelease, "releases")),
        ensure_dir(filename:join(NewRelease, "bin")),
        ensure_dir(filename:join(NewRelease, "releases")),
        ensure_dir(StateDirectory),
        ensure_dir(BackupDirectory),
        ensure_dir(BinDirectory),
        ok = file:change_mode(StateDirectory, 8#700),
        ok = file:change_mode(BackupDirectory, 8#700),
        ok = file:write_file(filename:join(OldRelease, "releases/start_erl.data"), <<"17.1.1 0.1.0\n">>),
        ok = file:write_file(filename:join(NewRelease, "releases/start_erl.data"), <<"17.1.1 0.2.0\n">>),
        ok = file:write_file(ConfigFile, <<"original-config">>),
        ok = file:write_file(OriginalConfig, <<"original-config">>),
        ok = file:write_file(KeyFile, binary:copy(<<1>>, 32)),
        ok = file:change_mode(KeyFile, 8#600),
        ok = file:make_symlink(OldRelease, CurrentLink),
        ok = file:write_file(ActiveFile, <<"active">>),
        write_release_cli(OldRelease),
        write_release_cli(NewRelease),
        write_release_rpc(OldRelease),
        write_release_rpc(NewRelease),
        write_systemctl(BinDirectory),
        Env = [
            {"PATH", BinDirectory ++ ":" ++ os:getenv("PATH")},
            {"OPENDSC_SERVICE_USER", string:trim(os:cmd("id -un"))},
            {"CONFIG_FILE", ConfigFile},
            {"ORIGINAL_CONFIG", OriginalConfig},
            {"ACTIVE_FILE", ActiveFile},
            {"EVENT_FILE", EventFile},
            {"CLI_ARGS_FILE", CliArgsFile}
        ],
        Fun(#{
            base => Base,
            old_release => OldRelease,
            new_release => NewRelease,
            current_link => CurrentLink,
            config_file => ConfigFile,
            state_file => StateFile,
            backup_file => BackupFile,
            key_file => KeyFile,
            migrator => Migrator,
            event_file => EventFile,
            cli_args_file => CliArgsFile,
            external_file => ExternalFile,
            env => Env
        })
    after
        ok = file:del_dir_r(Base)
    end.

write_release_cli(Release) ->
    Script = filename:join([Release, "bin", "opendsc-backup"]),
    Contents = [
        "#!/usr/bin/env bash\nset -euo pipefail\n",
        "action=$1; shift\n",
        "printf '%s\\n' \"$action\" \"$@\" >>\"$CLI_ARGS_FILE\"\n",
        "case \"$action\" in\n",
        "create) output=; while (($#)); do if [[ $1 == --output ]]; then output=$2; shift 2; else shift; fi; done; cp \"$CONFIG_FILE\" \"$output\"; chmod 600 \"$output\" ;;\n",
        "verify) input=; while (($#)); do if [[ $1 == --input ]]; then input=$2; shift 2; else shift; fi; done; cmp -s \"$input\" \"$ORIGINAL_CONFIG\" ;;\n",
        "restore) input=; while (($#)); do if [[ $1 == --input ]]; then input=$2; shift 2; else shift; fi; done; cp \"$input\" \"$CONFIG_FILE\" ;;\n",
        "*) exit 2 ;;\n",
        "esac\n"
    ],
    ok = file:write_file(Script, Contents),
    ok = file:change_mode(Script, 8#755),
    ok.

write_release_rpc(Release) ->
    Script = filename:join([Release, "bin", "opendsc"]),
    Contents = [
        "#!/usr/bin/env bash\nset -euo pipefail\n",
        "printf '%s\\n' \"$2\" >>\"$EVENT_FILE\"\n"
    ],
    ok = file:write_file(Script, Contents),
    ok = file:change_mode(Script, 8#755),
    ok.

write_systemctl(BinDirectory) ->
    Script = filename:join(BinDirectory, "systemctl"),
    Contents = [
        "#!/usr/bin/env bash\nset -euo pipefail\n",
        "case \"$1\" in\n",
        "stop) rm -f \"$ACTIVE_FILE\" ;;\n",
        "start) if [[ ${FAIL_FIRST_START:-0} == 1 && ! -e \"$ACTIVE_FILE.first\" ]]; then touch \"$ACTIVE_FILE.first\"; exit 1; fi; touch \"$ACTIVE_FILE\" ;;\n",
        "is-active) test -e \"$ACTIVE_FILE\" ;;\n",
        "*) exit 2 ;;\n",
        "esac\n"
    ],
    ok = file:write_file(Script, Contents),
    ok = file:change_mode(Script, 8#755),
    ok.

write_migrator(Fixture, Body) ->
    Script = maps:get(migrator, Fixture),
    ok = file:write_file(Script, ["#!/usr/bin/env bash\nset -euo pipefail\n", Body]),
    ok = file:change_mode(Script, 8#755).

run_script(Fixture, Args) ->
    run_script(Fixture, Args, maps:get(env, Fixture)).

run_script(_Fixture, Args, Env) ->
    Script = filename:join([
        opendsc_config_test_support:repository_root(),
        "scripts",
        "interop",
        "f11-lifecycle.sh"
    ]),
    Port = open_port(
        {spawn_executable, "/bin/bash"},
        [binary, exit_status, use_stdio, stderr_to_stdout, {args, [Script | Args]}, {env, Env}]
    ),
    collect_port(Port, <<>>).

collect_port(Port, Output) ->
    receive
        {Port, {data, Bytes}} ->
            collect_port(Port, <<Output/binary, Bytes/binary>>);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after 10000 ->
        erlang:error(release_workflow_timeout)
    end.

ensure_dir(Path) ->
    filelib:ensure_dir(filename:join(Path, "placeholder")),
    case file:make_dir(Path) of
        ok -> ok;
        {error, eexist} -> ok
    end.

read_link(Path) ->
    {ok, Target} = file:read_link(Path),
    case filename:pathtype(Target) of
        absolute -> Target;
        relative -> filename:absname(filename:join(filename:dirname(Path), Target))
    end.

read_file(Path) ->
    {ok, Contents} = file:read_file(Path),
    Contents.

file_mode(Path) ->
    {ok, #file_info{mode = Mode}} = file:read_link_info(Path),
    Mode band 8#777.

assert_event(Fixture, Event) ->
    Contents = read_file(maps:get(event_file, Fixture)),
    ?assertMatch({_, _}, binary:match(Contents, Event)).

assert_events_in_order(Fixture, Events) ->
    Contents = read_file(maps:get(event_file, Fixture)),
    Positions = [element(1, binary:match(Contents, Event)) || Event <- Events],
    ?assertEqual(lists:sort(Positions), Positions).

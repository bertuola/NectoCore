-module(opendsc_manifest_validation_tests).
-include_lib("eunit/include/eunit.hrl").

manifest_validation_fixture_test() ->
    Valid = os:cmd(
        "escript scripts/check_manifest.escript test/governance/fixtures/manifest/valid"
    ),
    ?assertEqual(
        0,
        element(
            1,
            exec("escript scripts/check_manifest.escript test/governance/fixtures/manifest/valid")
        )
    ),
    ?assertEqual(
        1,
        element(
            1,
            exec("escript scripts/check_manifest.escript test/governance/fixtures/manifest/invalid")
        )
    ),
    ?assertNotEqual(nomatch, string:str(Valid, "Manifest")),
    ok.

undeclared_catalogue_entries_test_() ->
    {timeout, 30, fun undeclared_catalogue_entries/0}.

undeclared_catalogue_entries() ->
    with_manifest_fixture(
        fun(Root, AppDir) ->
            write_provider_sources(
                AppDir,
                [
                    {"fixture_events.erl",
                        <<"-module(fixture_events).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> #{events => [#{name => <<\"fixture.event\">>}]}.\n">>},
                    {"fixture_alarms.erl",
                        <<"-module(fixture_alarms).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> [#{type => fixture_alarm}].\n">>}
                ]
            ),
            write_manifest(AppDir, #{
                <<"providers">> => providers([<<"fixture_events">>], [<<"fixture_alarms">>])
            }),
            {1, Output} = run_manifest(Root),
            ?assertNotEqual(nomatch, binary:match(Output, <<"undeclared event fixture.event">>)),
            ?assertNotEqual(nomatch, binary:match(Output, <<"undeclared alarm fixture_alarm">>))
        end
    ).

undeclared_emitted_event_and_alarm_test_() ->
    {timeout, 30, fun undeclared_emitted_event_and_alarm/0}.

undeclared_emitted_event_and_alarm() ->
    with_manifest_fixture(
        fun(Root, AppDir) ->
            write_provider_sources(
                AppDir,
                [
                    {"fixture_emitter.erl",
                        <<"-module(fixture_emitter).\n"
                          "emit() ->\n"
                          "    necto_core_log:emit(<<\"fixture.unregistered\">>, #{}),\n"
                          "    opendsc_registry:routing_event(undefined, <<\"fixture.unregistered_route\">>, #{}),\n"
                          "    necto_alarm:raise(fixture_unregistered_alarm, {node, node()}, major, #{}).\n">>}
                ]
            ),
            write_manifest(AppDir, #{}),
            {1, Output} = run_manifest(Root),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"undeclared event fixture.unregistered">>)
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"undeclared event fixture.unregistered_route">>)
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"undeclared alarm fixture_unregistered_alarm">>)
            ),
            write_provider_sources(
                AppDir,
                [
                    {"fixture_events.erl",
                        <<"-module(fixture_events).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> #{events => [#{name => <<\"fixture.unregistered\">>}]}.\n">>},
                    {"fixture_alarms.erl",
                        <<"-module(fixture_alarms).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> [#{type => fixture_unregistered_alarm}].\n">>}
                ]
            ),
            write_manifest(AppDir, #{
                <<"providers">> => providers(
                    [<<"fixture_events">>],
                    [<<"fixture_alarms">>]
                ),
                <<"events">> => [<<"fixture.unregistered">>],
                <<"alarms">> => [<<"fixture_unregistered_alarm">>]
            }),
            {0, _} = run_manifest(Root)
        end
    ).

missing_catalogue_entries_test_() ->
    {timeout, 30, fun missing_catalogue_entries/0}.

missing_catalogue_entries() ->
    with_manifest_fixture(
        fun(Root, AppDir) ->
            write_provider_sources(
                AppDir,
                [
                    {"fixture_events.erl",
                        <<"-module(fixture_events).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> #{events => [#{name => <<\"fixture.event\">>}]}.\n">>},
                    {"fixture_alarms.erl",
                        <<"-module(fixture_alarms).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> [#{type => fixture_alarm}].\n">>}
                ]
            ),
            write_manifest(AppDir, #{
                <<"providers">> => providers([<<"fixture_events">>], [<<"fixture_alarms">>]),
                <<"events">> => [<<"missing.event">>],
                <<"alarms">> => [<<"missing_alarm">>]
            }),
            {1, Output} = run_manifest(Root),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"missing catalogue entry missing.event">>)
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"missing catalogue entry missing_alarm">>)
            )
        end
    ).

store_declaration_fixture_test_() ->
    {timeout, 30, fun store_declaration_fixture/0}.

store_declaration_fixture() ->
    with_manifest_fixture(
        fun(Root, AppDir) ->
            write_provider_sources(
                AppDir,
                [
                    {"fixture_store.erl",
                        <<"-module(fixture_store).\n"
                          "start() -> ets:new(fixture_ets, [set]),\n"
                          "           dets:open_file(fixture_dets, []).\n">>}
                ]
            ),
            write_manifest(AppDir, #{}),
            {1, UndeclaredOutput} = run_manifest(Root),
            ?assertNotEqual(nomatch, binary:match(UndeclaredOutput, <<"undeclared store fixture_dets">>)),
            ?assertNotEqual(nomatch, binary:match(UndeclaredOutput, <<"undeclared store fixture_ets">>)),
            write_manifest(
                AppDir,
                #{<<"tables">> => [#{<<"name">> => <<"fixture_ets">>, <<"class">> => <<"invalid">>}]}
            ),
            {1, InvalidClassOutput} = run_manifest(Root),
            ?assertNotEqual(nomatch, binary:match(InvalidClassOutput, <<"invalid table name or ownership class">>))
        end
    ).

metric_and_management_fixture_test_() ->
    {timeout, 30, fun metric_and_management_fixture/0}.

metric_and_management_fixture() ->
    with_manifest_fixture(
        fun(Root, AppDir) ->
            write_source(
                AppDir,
                "lib/fixture_metrics.ex",
                <<"defmodule FixtureMetrics do\n"
                  "  Metric.counter(\"fixture.requests.total\", event_name: [:fixture])\n"
                  "  get \"/fixture/items\" do\n"
                  "  end\n"
                  "end\n">>
            ),
            write_manifest(AppDir, #{}),
            {1, Output} = run_manifest(Root),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"undeclared metric fixture.requests.total">>)
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"undeclared management resource GET /fixture/items">>)
            )
        end
    ).

conflicting_catalogue_providers_test_() ->
    {timeout, 30, fun conflicting_catalogue_providers/0}.

conflicting_catalogue_providers() ->
    with_manifest_fixture(
        fun(Root, AppDir) ->
            write_provider_sources(
                AppDir,
                [
                    {"fixture_events_a.erl",
                        <<"-module(fixture_events_a).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> #{events => [#{name => <<\"fixture.conflict\">>, level => info}]}.\n">>},
                    {"fixture_events_b.erl",
                        <<"-module(fixture_events_b).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> #{events => [#{name => <<\"fixture.conflict\">>, level => warning}]}.\n">>},
                    {"fixture_alarms_a.erl",
                        <<"-module(fixture_alarms_a).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> [#{type => fixture_conflict, severity => major}].\n">>},
                    {"fixture_alarms_b.erl",
                        <<"-module(fixture_alarms_b).\n"
                          "-export([definitions/0]).\n"
                          "definitions() -> [#{type => fixture_conflict, severity => minor}].\n">>}
                ]
            ),
            write_manifest(AppDir, #{
                <<"providers">> => providers(
                    [<<"fixture_events_a">>, <<"fixture_events_b">>],
                    [<<"fixture_alarms_a">>, <<"fixture_alarms_b">>]
                ),
                <<"events">> => [<<"fixture.conflict">>],
                <<"alarms">> => [<<"fixture_conflict">>]
            }),
            {1, Output} = run_manifest(Root),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"conflicting event provider fixture.conflict">>)
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(Output, <<"conflicting alarm provider fixture_conflict">>)
            )
        end
    ).

manifest_provider_precedence_and_fallback_test() ->
    with_application_env(
        necto_core,
        config_provider,
        legacy_config_provider,
        fun() ->
            ?assertEqual(
                opendsc_config,
                necto_manifest_provider:provider(
                    necto_core,
                    <<"config_provider">>,
                    config_provider,
                    default_config_provider
                )
            )
        end
    ),
    with_application_env(
        opendsc_manifest_missing_fixture,
        config_provider,
        legacy_config_provider,
        fun() ->
            ?assertEqual(
                legacy_config_provider,
                necto_manifest_provider:provider(
                    opendsc_manifest_missing_fixture,
                    <<"config_provider">>,
                    config_provider,
                    default_config_provider
                )
            )
        end
    ).

with_application_env(Application, Key, Value, Fun) ->
    Previous = application:get_env(Application, Key),
    ok = application:set_env(Application, Key, Value),
    try
        Fun()
    after
        case Previous of
            {ok, PreviousValue} -> ok = application:set_env(Application, Key, PreviousValue);
            undefined -> ok = application:unset_env(Application, Key)
        end
    end.

with_manifest_fixture(Fun) ->
    TmpDir = case os:getenv("TMPDIR") of
        false -> "/tmp";
        Dir -> Dir
    end,
    Root = filename:join(
        TmpDir,
        "necto-manifest-fixture-" ++ os:getpid() ++ "-" ++
            integer_to_list(erlang:unique_integer([positive]))
    ),
    AppDir = filename:join(Root, "fixture_core"),
    ok = file:make_dir(Root),
    ok = file:make_dir(AppDir),
    try
        Fun(Root, AppDir)
    after
        ok = file:del_dir_r(Root)
    end.

write_provider_sources(AppDir, Files) ->
    lists:foreach(
        fun({Path, Contents}) -> write_source(AppDir, filename:join("src", Path), Contents) end,
        Files
    ).

write_source(AppDir, RelativePath, Contents) ->
    Path = filename:join(AppDir, RelativePath),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, Contents).

write_manifest(AppDir, Overrides) ->
    Manifest = maps:merge(
        #{
            <<"name">> => <<"fixture_core">>,
            <<"kind">> => <<"core">>,
            <<"version">> => <<"1.0.0">>,
            <<"redundancy">> => #{<<"modes">> => [<<"A">>], <<"default">> => <<"A">>},
            <<"providers">> => providers([], []),
            <<"events">> => [],
            <<"alarms">> => [],
            <<"metrics">> => [],
            <<"tables">> => [],
            <<"management">> => []
        },
        Overrides
    ),
    Path = filename:join([AppDir, "priv", "necto.manifest.json"]),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, json:encode(Manifest)).

providers(EventProviders, AlarmProviders) ->
    #{
        <<"config_provider">> => <<"fixture_config">>,
        <<"catalogue_compat">> => <<"fixture_catalogue">>,
        <<"event_providers">> => EventProviders,
        <<"alarm_providers">> => AlarmProviders,
        <<"backup_items">> => []
    }.

run_manifest(Root) ->
    Escripter = case os:find_executable("escript") of
        false -> error(escript_not_found);
        Path -> Path
    end,
    Script = filename:absname("scripts/check_manifest.escript"),
    Port = open_port(
        {spawn_executable, Escripter},
        [
            binary,
            exit_status,
            use_stdio,
            stderr_to_stdout,
            {args, [Script, Root]}
        ]
    ),
    collect_manifest(Port, []).

collect_manifest(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect_manifest(Port, [Data | Acc]);
        {Port, {exit_status, Status}} ->
            {Status, iolist_to_binary(lists:reverse(Acc))}
    after 30000 ->
        case erlang:port_info(Port) of
            undefined -> ok;
            _ -> true = port_close(Port)
        end,
        {124, iolist_to_binary(lists:reverse([<<"manifest check timed out">> | Acc]))}
    end.

exec(Command) ->
    Port = open_port({spawn, Command}, [exit_status, stderr_to_stdout, eof]),
    collect_port(Port, 0, []).

collect_port(Port, Status, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect_port(Port, Status, [Data | Acc]);
        {Port, {exit_status, Status0}} ->
            collect_port(Port, Status0, Acc);
        {Port, eof} ->
            {Status, lists:flatten(lists:reverse(Acc))}
    after 30000 ->
        {124, "timed out"}
    end.

-module(opendsc_config_migration).
-moduledoc """
Prepare an offline Diameter-global migration, listener-global repair, or fresh
configuration reset in a new private configuration tree.

Source configuration is read-only; the existing audit journal and sequence
counter advance. This command neither starts OpenDSC nor installs or
activates the result. Migration and repair preserve credentials, verified
versions and last-known-good. A fresh reset retains credentials and the seven
current globals but discards peers, routes and prior configuration history;
it starts with one baseline version and no last-known-good. Audit journal and
sequence continuity are retained in all cases. Normal retention applies when
the new tree is subsequently activated.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| diameter_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; unreadable or invalid sources fail explicitly | cold | startup failure |
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |
| config_history_limit | bootstrap | Positive integer | 10 | Greater than zero | cold | startup failure |

Options are explicit local command inputs, not application environment.
`diameter_file`, `config_state_dir` and `release_root` select the verified source;
`bootstrap_file` selects its Erlang configuration; `global_file` contains the
complete seven-setting JSON object for migration. For listener-global repair,
`repair_listener_globals` is `true` and `global_file` must be absent; the existing
globals are preserved except for obsolete `listen_address` and `listen_port`.
For a fresh reset, `fresh_reset` is `true` and neither migration option may be
supplied; obsolete listener globals and all operational configuration except the
seven globals and management authority are discarded.
`output` is a new absolute directory under
a protected, service-owned parent outside release/repository directories.
An existing output is never reused. Failed preparation leaves an explicitly
incomplete private tree. An uncertain audit outcome may leave completed files;
they MUST NOT be activated or automatically replayed without reconciliation.
Run under the existing `opendsc.service` identity in maintenance mode so the
fixed native audit receipt checks remain effective.
""".
-include_lib("kernel/include/file.hrl").
-export([prepare/1, prepare/2, execute/1]).
-ifdef(TEST).
-export([prepare_test/3]).
-endif.

-doc "Unauthenticated preparation is disabled; use prepare/2 with an existing administrator credential. Introduced in 0.1.0.".
-spec prepare(map()) -> {ok, map()} | {error, term()}.
prepare(_) ->
    {error, audit_unavailable}.

-doc "Prepare a new private migration, repair, or fresh reset tree through the authenticated core command boundary with synchronized native audit. The source node must be stopped; this maintenance invocation must retain the opendsc.service audit identity. Introduced in 0.1.0.".
-spec prepare(binary(), map()) -> {ok, map()} | {error, term()}.
prepare(Token, Options) ->
    prepare_audited(Token, Options, native).

-ifdef(TEST).
-doc "Use an isolated trusted test writer with the real protected source sequence store; no alternative writer is accepted in production. Introduced in 0.1.0.".
prepare_test(Token, Options, Write) ->
    prepare_audited(Token, Options, {test, Write}).
-endif.

prepare_audited(Token, Options, Audit) ->
    try
        ensure(
            lists:all(fun(Name) -> whereis(Name) =:= undefined end, [
                opendsc_config, opendsc_service, opendsc_audit, opendsc_audit_sup
            ]) andalso persistent_term:get({opendsc, config}, undefined) =:= undefined,
            node_running
        ),
        Plan = plan(Options),
        {ok, Manager} = need_start(opendsc_config:start_link(#{offline_migration => Plan})),
        try
            with_audit(Audit, Options, fun() ->
                opendsc_config:command(
                    Token, {command_name(Options), maps:get(source_version, Plan), Options}
                )
            end)
        after
            stop_authority(Manager)
        end
    catch
        throw:{migration_error, Reason} -> {error, Reason}
    end.

stop_authority(Pid) ->
    try
        gen_server:stop(Pid, normal, 1000)
    catch
        exit:{noproc, _} ->
            ok;
        exit:{timeout, _} ->
            unlink(Pid),
            exit(Pid, kill),
            ok
    end.

with_audit(native, #{release_root := Release}, Command) ->
    {ok, Sup} = need_start(opendsc_audit_sup:start_link()),
    try
        case opendsc_audit_sup:activate_maintenance(Release) of
            {ok, _} -> Command();
            {error, _} -> {error, audit_unavailable}
        end
    after
        gen_server:stop(Sup, normal, infinity)
    end;
with_audit(Test, Options, Command) ->
    with_test_audit(Test, Options, Command).

-ifdef(TEST).
with_test_audit({test, Write}, #{config_state_dir := State, release_root := Release}, Command) ->
    Adapter = #{
        write => Write,
        recover => fun(_) -> {ok, []} end,
        sequence => #{
            open => fun(High, _) ->
                opendsc_config_store:open_audit_sequence(State, Release, High)
            end,
            reserve => fun(Store, Next, _) ->
                opendsc_config_store:reserve_audit_sequence(Store, Next)
            end
        }
    },
    case opendsc_audit:start_link(Adapter) of
        {ok, Pid} ->
            try
                Command()
            after
                gen_server:stop(Pid, normal, infinity)
            end;
        {error, _} ->
            {error, audit_unavailable}
    end.
-else.
with_test_audit(_, _, _) ->
    {error, audit_unavailable}.
-endif.

command_name(#{fresh_reset := true}) -> reset_configuration;
command_name(_) -> migrate_globals.

plan(
    #{
        bootstrap_file := Bootstrap,
        output := Output,
        diameter_file := Diameter,
        config_state_dir := State,
        release_root := Release,
        fresh_reset := true
    } = Options
) ->
    ensure(
        not maps:is_key(global_file, Options) andalso
            not maps:is_key(repair_listener_globals, Options),
        invalid_options
    ),
    ensure(
        lists:all(fun valid_path/1, [Bootstrap, Output, Diameter, State, Release]),
        invalid_options
    ),
    prepare_valid(Options);
plan(
    #{
        bootstrap_file := Bootstrap,
        output := Output,
        diameter_file := Diameter,
        config_state_dir := State,
        release_root := Release,
        repair_listener_globals := true
    } = Options
) ->
    ensure(not maps:is_key(global_file, Options), invalid_options),
    ensure(
        lists:all(fun valid_path/1, [Bootstrap, Output, Diameter, State, Release]),
        invalid_options
    ),
    prepare_valid(Options);
plan(
    #{
        bootstrap_file := Bootstrap,
        global_file := Global,
        output := Output,
        diameter_file := Diameter,
        config_state_dir := State,
        release_root := Release
    } = Options
) when
    (is_list(Bootstrap) orelse is_binary(Bootstrap)),
    (is_list(Global) orelse is_binary(Global)),
    (is_list(Output) orelse is_binary(Output)),
    (is_list(Diameter) orelse is_binary(Diameter)),
    (is_list(State) orelse is_binary(State)),
    (is_list(Release) orelse is_binary(Release))
->
    ensure(
        lists:all(fun valid_path/1, [Bootstrap, Global, Output, Diameter, State, Release]),
        invalid_options
    ),
    prepare_valid(Options);
plan(_) ->
    fail(invalid_options).

valid_path(Value) when is_binary(Value), byte_size(Value) > 0 ->
    binary:match(Value, <<0>>) =:= nomatch andalso
        is_binary(unicode:characters_to_binary(Value));
valid_path(Value) when is_list(Value), Value =/= [] ->
    lists:all(fun(C) -> is_integer(C) andalso C > 0 andalso C =< 16#10FFFF end, Value) andalso
        is_binary(unicode:characters_to_binary(Value));
valid_path(_) ->
    false.

prepare_valid(Options) ->
    Store = need(opendsc_config_store:prepare_read_only(Options)),
    {ok, Current, Retained} = need_primary(opendsc_config_store:load_primary(Store)),
    {Lkg, LkgBytes} = need_raw(opendsc_config_store:load_last_known_good_raw(Store)),
    Snapshot = #{
        history => [opendsc_config_store:canonical(D) || D <- Retained],
        last_known_good => LkgBytes
    },
    Global = migration_global(Current, Options),
    RawVersions = [
        need_raw(opendsc_config_store:load_version_raw(Store, Version))
     || Version <- lists:sort(maps:keys(maps:get(version_identities, Store)))
    ],
    Versions = [Entry || {Entry, _} <- RawVersions],
    Known = unique_versions([maps:remove(<<"history">>, Current), Lkg | Versions], #{}),
    Version = lists:max(maps:keys(Known)) + 1,
    _ = need(opendsc_config_schema:global(Global)),
    Applications = read_bootstrap(maps:get(bootstrap_file, Options)),
    Environment = source_environment(Applications, Options),
    Output = maps:get(output, Options),
    Release = maps:get(release_root, Options),
    ensure(filename:pathtype(Output) =:= absolute, invalid_output),
    ensure(file:read_link_info(Output) =:= {error, enoent}, output_exists),
    ensure(not path_under(Output, maps:get(config_state_dir, Options)), invalid_output),
    need_ok(opendsc_alarm_history_path:validate(Output, Release)),
    Primary = filename:join(Output, "diameter.json"),
    State = filename:join(Output, "state"),
    Bootstrap = filename:join(Output, "sys.config"),
    NewEnvironment = (maps:without(
        [peers_file | opendsc_config_schema:global_settings()], Environment
    ))#{
        diameter_file => Primary,
        config_state_dir => State,
        backup_bootstrap_file => Bootstrap
    },
    Config = need(opendsc_config_schema:bootstrap_global(NewEnvironment, Global)),
    Candidate = migration_candidate(Current, Global, Options),
    {Operational, _Metadata} = need_decode(
        opendsc_config_schema:decode(
            Candidate, Config#{source => seed, primary_identity => maps:get(origin_host, Config)}
        )
    ),
    Document = need(opendsc_config_store:document(Version, Operational)),
    History =
        case maps:get(fresh_reset, Options, false) of
            true ->
                [Document];
            false ->
                lists:sublist(
                    [Document | [json:decode(Bytes) || Bytes <- maps:get(history, Snapshot)]],
                    maps:get(config_history_limit, Config)
                )
        end,
    Manifest = [maps:with([<<"version">>, <<"sha256">>], Entry) || Entry <- History],
    NewPrimary = Document#{<<"history">> => Manifest},
    need_ok(opendsc_config_store:verify(NewPrimary, stored)),
    NewApplications = [
        case Entry of
            {opendsc, _} -> {opendsc, lists:sort(maps:to_list(NewEnvironment))};
            _ -> Entry
        end
     || Entry <- Applications
    ],
    #{
        options => Options,
        store => Store,
        config => Config#{
            config_state_dir => maps:get(config_state_dir, Options),
            diameter_file => maps:get(diameter_file, Options)
        },
        operational => Operational,
        source_version => maps:get(<<"version">>, Current),
        source_signature => crypto:hash(
            sha256,
            term_to_binary(
                {Current, Known, RawVersions, LkgBytes, Applications, Global}, [deterministic]
            )
        ),
        applications => NewApplications,
        document => NewPrimary,
        versions =>
            case maps:get(fresh_reset, Options, false) of
                true ->
                    [{Version, opendsc_config_store:canonical(Document)}];
                false ->
                    [
                        {Version, opendsc_config_store:canonical(Document)}
                        | [{maps:get(<<"version">>, Entry), Bytes} || {Entry, Bytes} <- RawVersions]
                    ]
            end,
        last_known_good =>
            case maps:get(fresh_reset, Options, false) of
                true -> none;
                false -> {bytes, maps:get(last_known_good, Snapshot)}
            end,
        result => #{
            version => Version,
            bootstrap_file => Bootstrap,
            diameter_file => Primary,
            config_state_dir => State
        }
    }.

migration_candidate(Current, Global, #{fresh_reset := true}) ->
    #{
        <<"schema_version">> => 1,
        <<"global">> => Global,
        <<"peers">> => [],
        <<"routes">> => [],
        <<"management_users">> => maps:get(<<"management_users">>, Current, [])
    };
migration_candidate(Current, Global, _) ->
    (maps:without([<<"version">>, <<"sha256">>, <<"history">>], Current))#{
        <<"global">> => Global
    }.

migration_global(Current, #{fresh_reset := true}) ->
    Global = maps:get(<<"global">>, Current, undefined),
    ensure(is_map(Global), missing_global),
    maps:without([<<"listen_address">>, <<"listen_port">>, <<"sctp_listeners">>], Global);
migration_global(Current, #{repair_listener_globals := true}) ->
    Global = maps:get(<<"global">>, Current, undefined),
    ensure(is_map(Global), missing_global),
    Obsolete = [<<"listen_address">>, <<"listen_port">>],
    ensure(lists:any(fun(Key) -> maps:is_key(Key, Global) end, Obsolete), nothing_to_repair),
    maps:without(Obsolete, Global);
migration_global(Current, Options) ->
    ensure(not maps:is_key(<<"global">>, Current), global_already_present),
    read_json(maps:get(global_file, Options), 65536).

-doc "Execute the fixed offline plan only inside the admitted configuration authority. This internal executor is not an authentication API. Introduced in 0.1.0.".
-spec execute(map()) -> {ok, map()} | {error, term()}.
execute(#{options := Options, source_signature := Signature} = Plan) ->
    try
        ensure(self() =:= whereis(opendsc_config), audit_unavailable),
        Fresh = plan(Options),
        ensure(maps:get(source_signature, Fresh) =:= Signature, source_changed),
        #{bootstrap_file := Bootstrap, diameter_file := Primary, config_state_dir := State} =
            Result = maps:get(result, Plan),
        publish(
            maps:get(output, Options),
            Primary,
            State,
            Bootstrap,
            maps:get(applications, Plan),
            maps:get(document, Plan),
            maps:get(versions, Plan),
            maps:get(last_known_good, Plan),
            audit_sequence(Options)
        ),
        {ok, Result}
    catch
        throw:{migration_error, Reason} -> {error, Reason}
    end;
execute(_) ->
    {error, audit_unavailable}.

source_environment(Applications, Options) ->
    Entries = [Values || {opendsc, Values} <- Applications],
    ensure(length(Entries) =:= 1, invalid_bootstrap),
    [Values] = Entries,
    ensure(is_list(Values), invalid_bootstrap),
    ensure(
        lists:all(
            fun
                ({Key, _}) when is_atom(Key) -> true;
                (_) -> false
            end,
            Values
        ),
        invalid_bootstrap
    ),
    Environment = maps:from_list(Values),
    ensure(map_size(Environment) =:= length(Values), duplicate_bootstrap_setting),
    Paths = [
        Path
     || Key <- [diameter_file, peers_file], {ok, Path} <- [maps:find(Key, Environment)]
    ],
    ensure(length(Paths) =:= 1, ambiguous_diameter_file),
    [Source] = Paths,
    Validated = need(
        opendsc_config_schema:bootstrap_files(
            (maps:without([peers_file | opendsc_config_schema:global_settings()], Environment))#{
                diameter_file => Source
            }
        )
    ),
    ensure(
        absolute_path(maps:get(diameter_file, Validated)) =:=
            absolute_path(maps:get(diameter_file, Options)),
        source_path_mismatch
    ),
    ensure(
        absolute_path(maps:get(config_state_dir, Validated)) =:=
            absolute_path(maps:get(config_state_dir, Options)),
        source_path_mismatch
    ),
    Environment.

unique_versions([], Acc) ->
    Acc;
unique_versions([#{<<"version">> := Version, <<"sha256">> := Digest} = Document | Rest], Acc) ->
    case maps:find(Version, Acc) of
        {ok, #{<<"sha256">> := Other}} when Other =/= Digest ->
            fail(version_content_alias);
        _ ->
            unique_versions(Rest, Acc#{Version => Document})
    end.

audit_sequence(#{config_state_dir := State, release_root := Release}) ->
    Path = filename:join(State, "audit-sequence.json"),
    case file:read_link_info(Path) of
        {error, enoent} ->
            none;
        {ok, _} ->
            {ok, _, _} = need_sequence(opendsc_config_store:open_audit_sequence(State, Release, 0)),
            {bytes, read_input(Path, 1024)};
        {error, Reason} ->
            fail({audit_sequence_unavailable, Reason})
    end.

publish(Output, Primary, State, Bootstrap, Applications, Document, Versions, Lkg, Audit) ->
    make_private_directory(Output),
    Marker = filename:join(Output, ".incomplete"),
    write_private(Marker, <<"Configuration preparation incomplete; do not activate this tree.\n">>),
    make_private_directory(State),
    VersionsDirectory = filename:join(State, "versions"),
    make_private_directory(VersionsDirectory),
    lists:foreach(
        fun({Version, Bytes}) ->
            Path = filename:join(VersionsDirectory, integer_to_list(Version) ++ ".json"),
            write_private(Path, Bytes)
        end,
        Versions
    ),
    case Lkg of
        none -> ok;
        {bytes, LkgBytes} -> write_private(filename:join(State, "last-known-good.json"), LkgBytes)
    end,
    case Audit of
        none -> ok;
        {bytes, Bytes} -> write_private(filename:join(State, "audit-sequence.json"), Bytes)
    end,
    write_private(Primary, opendsc_config_store:canonical(Document)),
    write_private(Bootstrap, io_lib:format("~tp.~n", [Applications])),
    lists:foreach(fun sync_directory/1, [VersionsDirectory, State, Output, filename:dirname(Output)]),
    need_ok(file:delete(Marker)),
    sync_directory(Output).

make_private_directory(Path) ->
    need_ok(file:make_dir(Path)),
    need_ok(file:change_mode(Path, 8#700)).

write_private(Path, Bytes) ->
    File = need(file:open(Path, [write, raw, binary, exclusive])),
    try
        need_ok(file:change_mode(Path, 8#600)),
        need_ok(file:write(File, Bytes)),
        need_ok(file:sync(File))
    after
        need_ok(file:close(File))
    end.

sync_directory(Path) ->
    File = need(file:open(Path, [read, raw, directory])),
    try
        need_ok(file:sync(File))
    after
        need_ok(file:close(File))
    end.

read_input(Path, Maximum) ->
    Before = need(file:read_link_info(Path)),
    ensure(
        Before#file_info.type =:= regular andalso Before#file_info.size =< Maximum,
        invalid_source_file
    ),
    Bytes = need(file:read_file(Path)),
    After = need(file:read_link_info(Path)),
    ensure(
        Before#file_info{atime = undefined} =:= After#file_info{atime = undefined},
        source_changed
    ),
    Bytes.

read_json(Path, Maximum) ->
    Bytes = read_input(Path, Maximum),
    need(opendsc_config_schema:decode_json(Bytes)).

read_bootstrap(Path) ->
    Text = unicode:characters_to_list(read_input(Path, 1048576)),
    ensure(is_list(Text), invalid_bootstrap),
    case erl_scan:string(Text) of
        {ok, Tokens, _} ->
            case erl_parse:parse_term(Tokens) of
                {ok, Applications} when is_list(Applications) ->
                    ensure(
                        lists:all(
                            fun
                                ({App, Settings}) when is_atom(App), is_list(Settings) -> true;
                                (_) -> false
                            end,
                            Applications
                        ),
                        invalid_bootstrap
                    ),
                    Applications;
                _ ->
                    fail(invalid_bootstrap)
            end;
        _ ->
            fail(invalid_bootstrap)
    end.

path_under(Path, Parent) ->
    lists:prefix(filename:split(absolute_path(Parent)), filename:split(absolute_path(Path))).

absolute_path(Path) ->
    filename:absname(unicode:characters_to_binary(Path)).

need({ok, Value}) -> Value;
need({error, Reason}) -> fail(Reason).
need_raw({ok, Document, Bytes}) -> {Document, Bytes};
need_raw({error, Reason}) -> fail(Reason).
need_start({ok, _} = Result) -> Result;
need_start({error, _}) -> fail(authority_unavailable).
need_ok(ok) -> ok;
need_ok({error, Reason}) -> fail(Reason).
need_primary({ok, _, _} = Result) -> Result;
need_primary({error, Reason}) -> fail(Reason).
need_sequence({ok, _, _} = Result) -> Result;
need_sequence({error, Reason}) -> fail(Reason).
need_decode({ok, Operational, Metadata}) -> {Operational, Metadata};
need_decode({error, Reason}) -> fail(Reason).
ensure(true, _) -> ok;
ensure(false, Reason) -> fail(Reason).
fail(Reason) -> throw({migration_error, Reason}).

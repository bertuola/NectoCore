-module(opendsc_config_test_support).
-moduledoc "Owned private F10 file fixtures; catalogue ports must be supplied by the calling loopback test.".
-include_lib("kernel/include/file.hrl").
-export([
    with_fixture/2,
    document/1,
    inbound/2,
    catalogue/1,
    write_document/2,
    with_alarm_stub/1,
    alarm_submissions/0,
    repository_root/0,
    has_source_root/1,
    application_manifest/1,
    application_source_directories/1,
    install_environment/1,
    seed_global/2,
    set_global/2,
    global_setting/1,
    global_environment/1
]).

-doc "Build an explicit schema-1 seed's globals from fixture settings, retaining an explicitly supplied global object.".
seed_global(Document, Environment0) ->
    Environment = environment_map(Environment0),
    Defaults = #{
        vendor_id => 10415,
        tc_ms => 30000,
        tw_ms => 30000,
        capx_timeout_ms => 5000,
        dpa_timeout_ms => 2000
    },
    Encoded = json:decode(
        opendsc_config_store:canonical_operational(#{
            peers => [],
            routes => [],
            global => maps:with(
                opendsc_config_schema:global_settings(), maps:merge(Defaults, Environment)
            )
        })
    ),
    maps:merge(#{<<"global">> => maps:get(<<"global">>, Encoded)}, Document).

-doc "Convert explicit JSON fixture globals into legacy-shaped inputs for fixture builders, never application environment.".
global_environment(Global) ->
    maps:from_list([
        {Key, maps:get(atom_to_binary(Key), Global)}
     || Key <- opendsc_config_schema:global_settings()
    ]).

-doc "Install fixture settings, moving legacy test inputs into a schema-1 seed before startup. Malformed/absent inputs and unsupported schemas remain negative fixtures; managed documents are never rewritten.".
install_environment(Environment0) ->
    Environment = environment_map(Environment0),
    case maps:find(diameter_file, Environment) of
        {ok, Path} ->
            case fixture_json(Path) of
                #{<<"schema_version">> := 1} = Document when
                    not is_map_key(<<"version">>, Document)
                ->
                    ok = file:write_file(Path, json:encode(seed_global(Document, Environment)));
                _ ->
                    ok
            end;
        error ->
            ok
    end,
    lists:foreach(
        fun(Key) -> ok = application:unset_env(opendsc, Key) end,
        opendsc_config_schema:global_settings() ++ [listen_address, listen_port, sctp_listeners]
    ),
    maps:foreach(
        fun(Key, Value) -> ok = application:set_env(opendsc, Key, Value) end,
        maps:without(
            opendsc_config_schema:global_settings() ++ [listen_address, listen_port, sctp_listeners], Environment
        )
    ).

-doc "Set one global value in a fresh seed fixture, refusing to alter a managed version.".
set_global(Key, Value) ->
    {ok, Path} = application:get_env(opendsc, diameter_file),
    #{<<"global">> := Global} = Document = fixture_json(Path),
    false = maps:is_key(<<"version">>, Document),
    Encoded = json:decode(
        opendsc_config_store:canonical_operational(#{
            peers => [], routes => [], global => #{Key => Value}
        })
    ),
    Updated = maps:merge(Global, maps:get(<<"global">>, Encoded)),
    file:write_file(Path, json:encode(Document#{<<"global">> => Updated})).

-doc "Read a global value from the explicit JSON fixture, including managed documents.".
global_setting(Key) ->
    {ok, Path} = application:get_env(opendsc, diameter_file),
    #{<<"global">> := Global} = fixture_json(Path),
    maps:find(atom_to_binary(Key), Global).

environment_map(Input) when is_map(Input) -> Input;
environment_map(Input) when is_list(Input) -> maps:from_list(Input).

fixture_json(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} ->
            try json:decode(Bytes) of
                Document -> Document
            catch
                error:_ -> malformed_fixture
            end;
        {error, enoent} ->
            absent_fixture;
        {error, Reason} ->
            error({fixture_read_failed, Reason})
    end.

-doc "Find the repository root containing the active test build.".
repository_root() ->
    find_repository_root(filename:absname(code:lib_dir(opendsc))).

find_repository_root(Directory) ->
    case filelib:is_regular(filename:join(Directory, "rebar.config")) of
        true ->
            Directory;
        false ->
            Parent = filename:dirname(Directory),
            case Parent =:= Directory of
                true -> error(repository_root_not_found);
                false -> find_repository_root(Parent)
            end
    end.

-doc "Check either supported project source layout.".
has_source_root(Directory) ->
    filelib:is_regular(filename:join([Directory, "src", "opendsc.erl"])) orelse
        filelib:is_regular(filename:join([Directory, "apps", "nf", "opendsc", "src", "opendsc.erl"])).

-doc "Select the relocated application manifest or the legacy project manifest.".
application_manifest(Root) ->
    Relocated = filename:join([Root, "apps", "nf", "opendsc", "src", "opendsc.app.src"]),
    case file:read_file_info(Relocated) of
        {ok, #file_info{type = regular}} -> Relocated;
        {error, enoent} -> filename:join([Root, "src", "opendsc.app.src"]);
        Error -> error({cannot_inspect_application_manifest, Relocated, Error})
    end.

-doc "Return the handwritten source directories for the selected project layout.".
application_source_directories(Root) ->
    Relocated = filename:join([Root, "apps", "nf", "opendsc", "src"]),
    RelocatedManifest = filename:join(Relocated, "opendsc.app.src"),
    case application_manifest(Root) of
        RelocatedManifest ->
            [Relocated, filename:join([Root, "apps", "nf", "opendsc_diameter", "src"])];
        _ ->
            [filename:join(Root, "src")]
    end.

-doc "Run a callback with a registered stand-in for the alarm service that accepts and records every submission.".
with_alarm_stub(Fun) ->
    Parent = self(),
    Pid = spawn_link(fun() ->
        true = register(necto_alarm, self()),
        Parent ! {alarm_stub_ready, self()},
        alarm_stub_loop([])
    end),
    Monitor = monitor(process, Pid),
    receive
        {alarm_stub_ready, Pid} -> ok
    after 1000 -> error(alarm_stub_not_ready)
    end,
    try
        Fun()
    after
        unlink(Pid),
        Pid ! stop,
        receive
            {'DOWN', Monitor, process, Pid, normal} -> ok;
            {'DOWN', Monitor, process, Pid, Reason} -> error({alarm_stub_failed, Reason})
        after 1000 -> error(alarm_stub_stop_timeout)
        end
    end.

-doc "Return recorded alarm submissions, oldest first.".
alarm_submissions() ->
    necto_alarm ! {submissions, self()},
    receive
        {alarm_submissions, Submissions} -> Submissions
    after 1000 -> error(alarm_stub_unavailable)
    end.

alarm_stub_loop(Submissions) ->
    receive
        {'$gen_call', From, {submit, Type, Object, Severity, Event}} ->
            gen:reply(From, ok),
            alarm_stub_loop([{Type, Object, Severity, Event} | Submissions]);
        {'$gen_call', From, _} ->
            gen:reply(From, ok),
            alarm_stub_loop(Submissions);
        {submissions, Caller} ->
            Caller ! {alarm_submissions, lists:reverse(Submissions)},
            alarm_stub_loop(Submissions);
        stop ->
            ok
    end.

-doc "Run a fixture callback, restoring permissions and deleting only its owned tree on every exit.".
with_fixture(_Parent, Fun) ->
    Directory = filename:absname(
        filename:join(
            "/tmp",
            "f10-config-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
        )
    ),
    ok = file:make_dir(Directory),
    try
        ok = file:change_mode(Directory, 8#700),
        State = filename:join(Directory, "state"),
        ok = file:make_dir(State),
        ok = file:change_mode(State, 8#700),
        Primary = filename:join(Directory, "current.json"),
        {ok, File} = file:open(Primary, [write, binary, exclusive]),
        try
            ok = file:change_mode(Primary, 8#600),
            ok = file:write(File, json:encode(document([])))
        after
            ok = file:close(File)
        end,
        Fun(#{
            directory => Directory,
            config_state_dir => State,
            diameter_file => Primary,
            last_known_good => filename:join(State, "last-known-good.json")
        })
    after
        cleanup(Directory)
    end.

-doc "Build an explicit schema-2 document; an empty peer list is intentional, not recovery fallback.".
document(Peers) ->
    #{<<"schema_version">> => 2, <<"peers">> => Peers, <<"routes">> => []}.

-doc "Build a synthetic inbound identity on an explicitly selected dedicated endpoint.".
inbound(Id, ListenerId) ->
    #{
        <<"id">> => Id,
        <<"origin_host">> => <<Id/binary, ".example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"listener_id">> => ListenerId
    }.

-doc "Build catalogue entries from {Id, Transport, Addresses, Port}; this neither binds nor reserves ports.".
catalogue(Endpoints) ->
    lists:foldl(
        fun({Id, Transport, Addresses, Port}, Acc) ->
            false = maps:is_key(Id, Acc),
            Acc#{Id => #{id => Id, transport => Transport, addresses => Addresses, port => Port}}
        end,
        #{},
        Endpoints
    ).

-doc "Replace only the fixture primary with synthetic JSON for startup/failure tests.".
write_document(#{diameter_file := Primary}, Document) ->
    ok = file:write_file(Primary, json:encode(Document)).

cleanup(Path) ->
    {ok, Info} = file:read_link_info(Path),
    case Info#file_info.type of
        directory ->
            ok = file:change_mode(Path, 8#700),
            {ok, Entries} = file:list_dir(Path),
            lists:foreach(fun(Name) -> cleanup(filename:join(Path, Name)) end, Entries),
            ok = file:del_dir(Path);
        _ ->
            ok = file:delete(Path)
    end.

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
    repository_root/0
]).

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

-doc "Run a callback with a registered stand-in for the alarm service that accepts and records every submission.".
with_alarm_stub(Fun) ->
    Parent = self(),
    Pid = spawn_link(fun() ->
        true = register(opendsc_alarm, self()),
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
    opendsc_alarm ! {submissions, self()},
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
            peers_file => Primary,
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
write_document(#{peers_file := Primary}, Document) ->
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

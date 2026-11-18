-module(opendsc_management_inventory_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

management_lock_reconciliation_test_() ->
    {timeout, 30, fun management_lock_reconciliation/0}.

management_lock_reconciliation() ->
    Root = filename:absname(
        filename:join([
            "_build",
            "management-inventory-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    ToolingPath = filename:join([Root, "config", "tooling.lock"]),
    OutputPath = filename:join(Root, "inventory.json"),
    try
        setup(Root),
        {ok, [Tooling]} = file:consult(ToolingPath),
        Management = maps:get(management, Tooling),
        [Package | _] = maps:get(packages, Management),
        BadPackage = Package#{checksum => lists:duplicate(64, $f)},
        BadManagement = Management#{packages => [BadPackage]},
        BadTooling = Tooling#{management => BadManagement, runtime_packages => []},
        ok = file:write_file(ToolingPath, io_lib:format("~tp.~n", [BadTooling])),
        {1, ChecksumOutput} = run(Root, OutputPath),
        ?assertNotEqual(
            nomatch,
            binary:match(ChecksumOutput, <<"Management Mix lock differs from config/tooling.lock">>)
        ),
        {ok, OriginalTooling} = file:read_file("config/tooling.lock"),
        ok = file:write_file(ToolingPath, OriginalTooling),
        write_fake_mix(Root, <<"../other">>),
        {2, CoreOutput} = run(Root, OutputPath),
        ?assertNotEqual(
            nomatch,
            binary:match(
                CoreOutput,
                <<"Management project core dependency identity differs from tooling lock">>
            )
        )
    after
        remove_owned(Root)
    end.

setup(Root) ->
    ToolingPath = filename:join([Root, "config", "tooling.lock"]),
    ok = filelib:ensure_dir(filename:join(Root, "owner")),
    ok = filelib:ensure_dir(ToolingPath),
    ok = filelib:ensure_dir(filename:join([Root, "bin", "mix"])),
    {ok, _} = file:copy("config/tooling.lock", ToolingPath),
    write_fake_mix(Root, <<"..">>).

write_fake_mix(Root, CorePath) ->
    MixPath = filename:join([Root, "bin", "mix"]),
    {ok, [Tooling]} = file:consult("config/tooling.lock"),
    Management = maps:get(management, Tooling),
    [Bandit | _] = maps:get(packages, Management),
    Inventory = #{
        <<"packages">> => [
            #{
                <<"name">> => <<"bandit">>,
                <<"version">> => list_to_binary(maps:get(version, Bandit)),
                <<"checksum">> => list_to_binary(maps:get(checksum, Bandit)),
                <<"dependencies">> => []
            }
        ],
        <<"core_dependency">> => #{
            <<"name">> => <<"opendsc">>,
            <<"path">> => CorePath,
            <<"manager">> => <<"rebar3">>
        },
        <<"application">> => #{
            <<"name">> => <<"opendsc_management">>,
            <<"version">> => <<"0.1.0">>
        },
        <<"elixir_runtime">> => #{
            <<"version">> => <<"1.20.5">>,
            <<"source_repository">> => <<"https://github.com/elixir-lang/elixir.git">>,
            <<"source_ref">> => <<"v1.20.5">>,
            <<"source_revision">> => <<"4a28692668bef879029291b7ff329a84a1f933bb">>
        },
        <<"elixir_version">> => <<"1.20.5">>,
        <<"otp_release">> => <<"29">>
    },
    Json = iolist_to_binary(json:encode(Inventory)),
    ok = file:write_file(MixPath, ["#!/bin/sh\nprintf '%s\\n' '", Json, "'\n"]),
    ok = file:change_mode(MixPath, 8#755).

run(Root, OutputPath) ->
    Exe = os:find_executable("escript"),
    Path = filename:join([Root, "bin"]) ++ ":" ++ os:getenv("PATH"),
    Port = open_port({spawn_executable, Exe}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [filename:absname("scripts/dependencies.escript"), "tools", "--output", OutputPath]},
        {cd, Root},
        {env, [{"ERL_FLAGS", "+S 1:1 +A 0"}, {"PATH", Path}]}
    ]),
    collect(Port, <<>>, erlang:monotonic_time(millisecond) + 30000).

collect(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        error({management_inventory_test_timeout, Output})
    end.

remove_owned(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            {ok, Names} = file:list_dir(Path),
            lists:foreach(fun(Name) -> remove_owned(filename:join(Path, Name)) end, Names),
            ok = file:del_dir(Path);
        {ok, #file_info{type = regular}} ->
            ok = file:delete(Path);
        {error, enoent} ->
            ok
    end.

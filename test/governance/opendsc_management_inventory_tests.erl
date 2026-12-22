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
    try
        setup(Root),
        {ok, [Tooling]} = file:consult(ToolingPath),
        Management = maps:get(management, Tooling),
        [Package | OtherPackages] = maps:get(packages, Management),
        BadPackage = Package#{checksum => lists:duplicate(64, $f)},
        BadManagement = Management#{packages => [BadPackage | OtherPackages]},
        BadTooling = Tooling#{management => BadManagement},
        ok = file:write_file(ToolingPath, io_lib:format("~tp.~n", [BadTooling])),
        {1, ChecksumOutput} = run(Root),
        ?assertNotEqual(
            nomatch,
            binary:match(ChecksumOutput, <<"Management Mix lock differs from config/tooling.lock">>)
        ),
        {ok, OriginalTooling} = file:read_file("config/tooling.lock"),
        ok = file:write_file(ToolingPath, OriginalTooling),
        [FirstRow | OtherRows] = Rows = mix_rows(),
        Extra = FirstRow#{<<"name">> => <<"unexpected_package">>},
        lists:foreach(
            fun(AlteredRows) ->
                write_fake_mix(Root, <<"../apps/nf/opendsc">>, AlteredRows),
                {1, PackageOutput} = run(Root),
                ?assertNotEqual(
                    nomatch,
                    binary:match(
                        PackageOutput, <<"Management Mix lock differs from config/tooling.lock">>
                    )
                )
            end,
            [OtherRows, [Extra | Rows]]
        ),
        write_fake_mix(Root, <<"../other">>),
        {2, CoreOutput} = run(Root),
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
    {ok, _} = file:copy(".tool-versions", filename:join(Root, ".tool-versions")),
    write_fake_mix(Root, <<"../apps/nf/opendsc">>).

write_fake_mix(Root, CorePath) ->
    write_fake_mix(Root, CorePath, mix_rows()).

mix_rows() ->
    {ok, [Tooling]} = file:consult("config/tooling.lock"),
    Management = maps:get(management, Tooling),
    [
        #{
            <<"name">> => atom_to_binary(Name),
            <<"package">> => atom_to_binary(Name),
            <<"version">> => list_to_binary(Version),
            <<"checksum">> => list_to_binary(Checksum),
            <<"dependencies">> => []
        }
     || #{name := Name, version := Version, checksum := Checksum} <- maps:get(packages, Management)
    ].

write_fake_mix(Root, CorePath, Rows) ->
    MixPath = filename:join([Root, "bin", "mix"]),
    Inventory = #{
        <<"packages">> => Rows,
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
    ok = file:write_file(MixPath, [
        "#!/bin/sh\nprintf '%s\\n' 'synthetic Mix diagnostic' >&2\nprintf '%s\\n' '",
        Json,
        "'\n"
    ]),
    ok = file:change_mode(MixPath, 8#755).

run(Root) ->
    Exe = os:find_executable("escript"),
    Path = filename:join([Root, "bin"]) ++ ":" ++ os:getenv("PATH"),
    Port = open_port({spawn_executable, Exe}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [filename:absname("scripts/dependencies.escript"), "check"]},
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

#!/usr/bin/env escript
%%! -noinput

-mode(compile).
-include_lib("kernel/include/file.hrl").

main([RepositoryRoot0, BuildRoot0, MixLib0, ElixirLib0]) ->
    RepositoryRoot = filename:absname(RepositoryRoot0),
    BuildRoot = filename:absname(BuildRoot0),
    MixLib = filename:absname(MixLib0),
    ElixirLib = filename:absname(ElixirLib0),
    Stage = filename:join(BuildRoot, "management-runtime"),
    {ok, [Lock]} = file:consult(filename:join(RepositoryRoot, "config/tooling.lock")),
    Management = maps:get(management, Lock),
    Packages = maps:get(packages, Management),
    NativePackages = maps:get(runtime_packages, Lock),
    NativeNames = [maps:get(name, Package) || Package <- NativePackages],
    RuntimePackages = [
        {maps:get(name, Package), maps:get(version, Package)}
     || Package <- Packages,
        maps:get(scope, Package) =:= runtime,
        not lists:member(maps:get(name, Package), NativeNames)
    ],
    true = lists:all(
        fun({Name, _}) -> is_atom(Name) andalso Name =/= opendsc end,
        RuntimePackages
    ),
    ok = recreate_stage(Stage),
    Apps = RuntimePackages ++ [{opendsc_management, "0.1.0"}],
    lists:foreach(fun({Name, Version}) -> stage_app(MixLib, Stage, Name, Version) end, Apps),
    lists:foreach(
        fun(Name) -> stage_elixir_app(ElixirLib, Stage, Name) end,
        [elixir, eex, logger]
    ),
    ok;
main(_) ->
    io:format(
        standard_error,
        "~s~n",
        [
            "Usage: stage_management_runtime.escript <repository-root> <build-root> <mix-lib> <elixir-lib>"
        ]
    ),
    halt(2).

recreate_stage(Stage) ->
    case file:read_link_info(Stage) of
        {ok, #file_info{type = directory}} ->
            ok = file:del_dir_r(Stage);
        {error, enoent} ->
            ok;
        Other ->
            error({invalid_management_stage, Stage, Other})
    end,
    file:make_dir(Stage).

stage_elixir_app(ElixirLib, Stage, Name) ->
    Directory = filename:join(filename:dirname(ElixirLib), atom_to_list(Name)),
    {Version, _} = app_version(Directory, Name),
    stage_app_directory(Directory, Stage, Name, Version).

stage_app(MixLib, Stage, Name, ExpectedVersion) ->
    Source = filename:join(MixLib, atom_to_list(Name)),
    {ActualVersion, _} = app_version(Source, Name),
    true = ActualVersion =:= ExpectedVersion,
    stage_app_directory(Source, Stage, Name, ActualVersion).

app_version(Directory, Name) ->
    AppFile = filename:join([Directory, "ebin", atom_to_list(Name) ++ ".app"]),
    {ok, [{application, Name, Properties}]} = file:consult(AppFile),
    {proplists:get_value(vsn, Properties), AppFile}.

stage_app_directory(Source, Stage, Name, Version) ->
    true = is_list(Version),
    Destination = filename:join(Stage, atom_to_list(Name) ++ "-" ++ Version),
    Cp = os:find_executable("cp"),
    Port = open_port(
        {spawn_executable, Cp},
        [binary, exit_status, use_stdio, stderr_to_stdout, {args, ["-aL", Source, Destination]}]
    ),
    case collect(Port, <<>>) of
        {0, _Output} -> ok;
        {Status, Output} -> error({management_app_copy_failed, Name, Status, Output})
    end.

collect(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, <<Acc/binary, Data/binary>>);
        {Port, {exit_status, Status}} ->
            {Status, Acc}
    after 30000 ->
        port_close(Port),
        error(management_app_copy_timeout)
    end.

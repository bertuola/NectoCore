-module(opendsc_devcontainer_tests).
-include_lib("eunit/include/eunit.hrl").

container_toolchain_matches_repository_locks_test() ->
    {ok, [ToolingLock]} = file:consult("config/tooling.lock"),
    {ok, ContainerLock} = file:read_file(".devcontainer/devcontainer.lock.json"),
    {ok, Containerfile} = file:read_file(".devcontainer/Containerfile"),
    {ok, DevcontainerConfig} = file:read_file(".devcontainer/devcontainer.json"),
    {ok, Bootstrap} = file:read_file(".devcontainer/post-create.sh"),

    OtpVersion = maps:get(version, maps:get(otp_release, ToolingLock)),
    Rebar = maps:get(rebar, ToolingLock),
    Elixir = maps:get(elixir_runtime, maps:get(management, ToolingLock)),
    ?assertNotEqual(nomatch, binary:match(ContainerLock, list_to_binary(OtpVersion))),
    ?assertNotEqual(nomatch, binary:match(Containerfile, list_to_binary(OtpVersion))),
    ?assertNotEqual(
        nomatch,
        binary:match(
            Containerfile,
            iolist_to_binary(["ARG REBAR3_VERSION=", maps:get(version, Rebar)])
        )
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(
            Containerfile,
            iolist_to_binary(["ARG REBAR3_SHA256=", maps:get(sha256, Rebar)])
        )
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(
            Containerfile,
            iolist_to_binary(["ARG ELIXIR_VERSION=", maps:get(version, Elixir)])
        )
    ),
    ?assertNotEqual(nomatch, binary:match(ContainerLock, list_to_binary(maps:get(version, Elixir)))),
    ?assertNotEqual(nomatch, binary:match(Containerfile, container_image(ContainerLock))),
    ?assertNotEqual(
        nomatch,
        binary:match(Containerfile, container_elixir_url(ContainerLock))
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(Containerfile, container_elixir_sha256(ContainerLock))
    ),
    ?assertNotEqual(nomatch, binary:match(DevcontainerConfig, <<"\"dockerfile\": \"Containerfile\"">>)),
    ?assertNotEqual(nomatch, binary:match(DevcontainerConfig, <<"post-create.sh">>)),
    ?assertNotEqual(nomatch, binary:match(Bootstrap, <<"scripts/check_otp.escript">>)),
    ?assertNotEqual(nomatch, binary:match(Bootstrap, <<"scripts/prepare_validator.sh">>)).

container_image(ContainerLock) ->
    {match, [Image]} = re:run(
        ContainerLock,
        <<"\"image\"\\s*:\\s*\"([^\"]+)\"">>,
        [{capture, [1], binary}]
    ),
    Image.

container_elixir_url(ContainerLock) ->
    {match, [Url]} = re:run(
        ContainerLock,
        <<"\"url\"\\s*:\\s*\"([^\"]+)\"">>,
        [{capture, [1], binary}]
    ),
    Url.

container_elixir_sha256(ContainerLock) ->
    {match, [Sha256]} = re:run(
        ContainerLock,
        <<"\"sha256\"\\s*:\\s*\"([^\"]+)\"">>,
        [{capture, [1], binary}]
    ),
    Sha256.

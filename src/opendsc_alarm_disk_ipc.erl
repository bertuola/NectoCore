-module(opendsc_alarm_disk_ipc).
-moduledoc <<
    "Obtain Linux Unix-domain peer credentials for the managed disk sampler.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([self_credentials/0, peer_credentials/1, check_credentials_support/0]).

-doc "Verify the Linux native peer-credential ABI against this process before use. Introduced in F5 (unreleased).".
-spec check_credentials_support() -> ok | {error, atom()}.
check_credentials_support() ->
    case {os:type(), self_credentials()} of
        {{unix, linux}, {ok, Self}} ->
            Path = <<0, "opendsc-f5-credential-", (crypto:strong_rand_bytes(16))/binary>>,
            with_socket(fun(Listener) -> check_listener(Listener, Path, Self) end);
        {{unix, linux}, {error, _} = Error} ->
            Error;
        _ ->
            {error, unsupported_platform}
    end.

-doc "Return the current Linux process identity for IPC credential validation. Introduced in F5 (unreleased).".
-spec self_credentials() -> {ok, map()} | {error, atom()}.
self_credentials() ->
    case os:type() of
        {unix, linux} -> read_self_credentials();
        _ -> {error, unsupported_platform}
    end.

-doc "Read Linux SO_PEERCRED from a connected Unix socket. Introduced in F5 (unreleased).".
-spec peer_credentials(term()) -> {ok, map()} | {error, atom()}.
peer_credentials(Socket) ->
    case os:type() of
        {unix, linux} -> read_peer_credentials(Socket);
        _ -> {error, unsupported_platform}
    end.

check_listener(Listener, Path, Self) ->
    case socket:bind(Listener, #{family => local, path => Path}) of
        ok ->
            case socket:listen(Listener) of
                ok -> with_socket(fun(Client) -> check_client(Listener, Client, Path, Self) end);
                {error, _} -> {error, credentials_unavailable}
            end;
        {error, _} ->
            {error, credentials_unavailable}
    end.

check_client(Listener, Client, Path, Self) ->
    case socket:connect(Client, #{family => local, path => Path}, 1000) of
        ok ->
            case socket:accept(Listener, 1000) of
                {ok, Server} ->
                    try
                        case {peer_credentials(Client), peer_credentials(Server)} of
                            {{ok, Self}, {ok, Self}} -> ok;
                            _ -> {error, credentials_unavailable}
                        end
                    after
                        socket:close(Server)
                    end;
                {error, _} ->
                    {error, credentials_unavailable}
            end;
        {error, _} ->
            {error, credentials_unavailable}
    end.

with_socket(Fun) ->
    case socket:open(local, stream, default) of
        {ok, Socket} ->
            try
                Fun(Socket)
            after
                socket:close(Socket)
            end;
        {error, _} ->
            {error, credentials_unavailable}
    end.

read_self_credentials() ->
    case file:open("/proc/self/status", [read, raw, binary]) of
        {ok, File} ->
            try
                case file:read(File, 65536) of
                    {ok, Status} -> parse_self_credentials(Status);
                    _ -> {error, credentials_unavailable}
                end
            after
                file:close(File)
            end;
        {error, _} ->
            {error, credentials_unavailable}
    end.

parse_self_credentials(Status) ->
    case {effective_id(Status, <<"Uid">>), effective_id(Status, <<"Gid">>)} of
        {{ok, Uid}, {ok, Gid}} ->
            {ok, #{pid => list_to_integer(os:getpid()), uid => Uid, gid => Gid}};
        _ ->
            {error, credentials_unavailable}
    end.

effective_id(Status, Name) ->
    Pattern = <<"(?:^|\\n)", Name/binary, ":\\s+\\d+\\s+(\\d+)">>,
    case re:run(Status, Pattern, [{capture, [1], binary}]) of
        {match, [Id]} -> {ok, binary_to_integer(Id)};
        nomatch -> {error, credentials_unavailable}
    end.

read_peer_credentials(Socket) ->
    try socket:getopt_native(Socket, {socket, 17}, 12) of
        {ok, <<Pid:32/native-signed, Uid:32/native-unsigned, Gid:32/native-unsigned>>} when
            Pid > 0
        ->
            {ok, #{pid => Pid, uid => Uid, gid => Gid}};
        _ ->
            {error, credentials_unavailable}
    catch
        error:badarg -> {error, credentials_unavailable};
        error:function_clause -> {error, credentials_unavailable}
    end.

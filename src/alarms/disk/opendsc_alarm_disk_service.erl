-module(opendsc_alarm_disk_service).
-moduledoc <<
    "Independently supervised Linux disk-sampling service.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the same validated history path used by OpenDSC.\n"
>>.
-include_lib("kernel/include/file.hrl").
-export([start/1]).
-ifdef(TEST).
-export([request_timeout/3]).
-endif.

-doc "Run the disk sampler only inside its expected systemd user-service cgroup. Introduced in F5 (unreleased).".
-spec start(file:filename_all()) -> {error, term()}.
start(History) ->
    case opendsc_alarm_roots:validate_history(History) of
        {ok, Release} ->
            case opendsc_alarm_disk_lock:prepare(History, Release) of
                {ok, Lock} -> start_validated(History, Lock);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

start_validated(History, Lock) ->
    case
        {
            opendsc_alarm_disk_ipc:check_credentials_support(),
            opendsc_alarm_disk_ipc:self_credentials()
        }
    of
        {ok, {ok, #{pid := Pid, uid := Uid}}} ->
            case opendsc_alarm_disk_cgroup:verify(Pid, Uid, Lock) of
                ok -> start_listener(History, Lock, Uid);
                {error, _} -> {error, service_authentication_failed}
            end;
        _ ->
            {error, credentials_unavailable}
    end.

start_listener(History, Lock, Uid) ->
    Path = filename:join(filename:dirname(Lock), ".opendsc-disk-sample.sock"),
    case Path =:= History orelse byte_size(unicode:characters_to_binary(Path)) > 107 of
        true ->
            {error, invalid_socket_path};
        false ->
            case remove_stale_socket(Path, Uid) of
                ok -> bind_listener(Path, Lock, Uid);
                {error, _} = Error -> Error
            end
    end.

remove_stale_socket(Path, Uid) ->
    case file:read_link_info(Path) of
        {error, enoent} ->
            ok;
        {ok, #file_info{type = other, uid = Uid, mode = Mode, links = 1}} when
            Mode band 8#170000 =:= 8#140000, Mode band 8#7777 =:= 8#600
        ->
            case file:delete(Path) of
                ok -> ok;
                {error, Reason} -> {error, {socket_cleanup_failed, Reason}}
            end;
        _ ->
            {error, unsafe_socket_path}
    end.

bind_listener(Path, Lock, Uid) ->
    case socket:open(local, stream, default) of
        {ok, Listener} ->
            try
                case socket:bind(Listener, #{family => local, path => Path}) of
                    ok -> configure_listener(Listener, Path, Lock, Uid);
                    {error, Reason} -> {error, {socket_bind_failed, Reason}}
                end
            after
                socket:close(Listener)
            end;
        {error, Reason} ->
            {error, {socket_open_failed, Reason}}
    end.

configure_listener(Listener, Path, Lock, Uid) ->
    case file:read_link_info(Path) of
        {ok, #file_info{inode = Inode, major_device = Device, minor_device = Minor}} ->
            try
                case file:change_mode(Path, 8#600) of
                    ok ->
                        case socket:listen(Listener, 8) of
                            ok -> serve(Listener, Lock, Uid);
                            {error, Reason} -> {error, {socket_listen_failed, Reason}}
                        end;
                    {error, Reason} ->
                        {error, {socket_permissions_failed, Reason}}
                end
            after
                remove_own_socket(Path, Inode, Device, Minor)
            end;
        _ ->
            {error, socket_identity_unavailable}
    end.

remove_own_socket(Path, Inode, Device, Minor) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = other, inode = Inode, major_device = Device, minor_device = Minor}} ->
            case file:delete(Path) of
                ok -> ok;
                {error, Reason} -> logger:error("Disk sampler socket cleanup failed: ~p", [Reason])
            end;
        _ ->
            logger:error("Disk sampler socket identity changed before cleanup")
    end.

serve(Listener, Lock, Uid) ->
    case socket:accept(Listener) of
        {ok, Client} ->
            try
                serve_client(Client, Lock, Uid)
            after
                socket:close(Client)
            end,
            serve(Listener, Lock, Uid);
        {error, Reason} ->
            {error, {socket_accept_failed, Reason}}
    end.

serve_client(Client, Lock, Uid) ->
    case opendsc_alarm_disk_ipc:peer_credentials(Client) of
        {ok, #{uid := Uid}} ->
            case socket:recv(Client, 18, 1000) of
                {ok, Request} ->
                    case opendsc_alarm_disk_protocol:decode_request(Request) of
                        {ok, {Kind, Timeout, SentAt}} ->
                            case
                                request_timeout(Timeout, SentAt, erlang:system_time(millisecond))
                            of
                                {ok, Remaining} -> execute(Client, Lock, Kind, Remaining);
                                {error, _} = Error -> send_result(Client, Error)
                            end;
                        {error, _} ->
                            logger:warning("Invalid disk sampler request")
                    end;
                {error, _} ->
                    logger:warning("Incomplete disk sampler request")
            end;
        _ ->
            logger:warning("Unauthenticated disk sampler client")
    end.

-doc "Calculate remaining request time for deterministic tests. Introduced in F5 (unreleased).".
-spec request_timeout(term(), term(), term()) ->
    {ok, pos_integer()} | {error, service_timeout}.
request_timeout(Timeout, SentAt, Now) when
    is_integer(Timeout),
    Timeout > 0,
    is_integer(SentAt),
    SentAt > 0,
    is_integer(Now)
->
    Age = Now - SentAt,
    case Age >= 0 andalso Age < Timeout of
        true -> {ok, Timeout - Age};
        false -> {error, service_timeout}
    end;
request_timeout(_, _, _) ->
    {error, service_timeout}.

execute(Client, Lock, Kind, Timeout) ->
    Parent = self(),
    {Worker, Monitor} = spawn_monitor(fun() ->
        Parent ! {self(), sample(Lock, Kind, Timeout)}
    end),
    receive
        {Worker, Result} ->
            erlang:demonitor(Monitor, [flush]),
            case whereis(opendsc_alarm_disk_command_flight) of
                undefined -> send_result(Client, Result);
                _ -> fail_service()
            end;
        {'DOWN', Monitor, process, Worker, _} ->
            fail_service()
    after Timeout + 500 ->
        fail_service()
    end.

-ifdef(TEST).
sample(Lock, sample, Timeout) ->
    case os:getenv("F5_TEST_DISK_COMMAND") of
        false -> opendsc_alarm_disk_command:run_service(Lock, sample, Timeout);
        Command -> opendsc_alarm_disk_command:run_service_test(Lock, Command, Timeout)
    end;
sample(Lock, Kind, Timeout) ->
    opendsc_alarm_disk_command:run_service(Lock, Kind, Timeout).
-else.
sample(Lock, Kind, Timeout) ->
    opendsc_alarm_disk_command:run_service(Lock, Kind, Timeout).
-endif.

-spec fail_service() -> no_return().
fail_service() ->
    logger:error("Disk sampler worker did not terminate; restarting supervised service"),
    erlang:halt(1).

send_result(Client, Result) ->
    Safe =
        case Result of
            {ok, _} ->
                Result;
            {error, Reason} when
                Reason =:= command_busy;
                Reason =:= command_timeout;
                Reason =:= command_failed;
                Reason =:= output_too_large;
                Reason =:= unsafe_service_configuration
            ->
                Result;
            {error, Reason} ->
                logger:error("Disk sampler command failed: ~p", [Reason]),
                {error, command_failed}
        end,
    case opendsc_alarm_disk_protocol:encode_response(Safe) of
        {ok, Header, Payload} ->
            case socket:send(Client, [Header, Payload], 1000) of
                ok -> ok;
                {error, _} -> logger:warning("Disk sampler client disconnected")
            end;
        {error, _} ->
            logger:error("Invalid disk sampler response")
    end.

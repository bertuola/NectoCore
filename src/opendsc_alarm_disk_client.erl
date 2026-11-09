-module(opendsc_alarm_disk_client).
-moduledoc <<
    "Authenticated bounded client for the independent Linux disk sampler.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the validated sampler lock path and deadline.\n"
>>.
-include_lib("kernel/include/file.hrl").
-export([request/3]).

-doc "Request a sample from the authenticated systemd user service. Introduced in F5 (unreleased).".
-spec request(file:filename_all(), atom(), term()) -> {ok, binary()} | {error, atom()}.
request(Lock, Kind, Timeout) ->
    case opendsc_alarm_disk_protocol:encode_request(Kind, Timeout) of
        {error, _} = Error ->
            Error;
        {ok, Request} ->
            case os:type() of
                {unix, linux} -> request_linux(Lock, Request, Timeout);
                _ -> {error, unsupported_platform}
            end
    end.

request_linux(Lock, Request, Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    case
        {
            opendsc_alarm_disk_ipc:check_credentials_support(),
            opendsc_alarm_disk_ipc:self_credentials()
        }
    of
        {ok, {ok, #{uid := Uid}}} ->
            Path = filename:join(filename:dirname(Lock), ".opendsc-disk-sample.sock"),
            case safe_socket(Path, Uid) of
                ok -> connect(Path, Lock, Uid, Request, Deadline);
                {error, _} = Error -> Error
            end;
        _ ->
            {error, credentials_unavailable}
    end.

safe_socket(Path, Uid) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = other, uid = Uid, mode = Mode, links = 1}} when
            Mode band 8#170000 =:= 8#140000, Mode band 8#7777 =:= 8#600
        ->
            ok;
        {error, enoent} ->
            {error, service_unavailable};
        _ ->
            {error, service_authentication_failed}
    end.

connect(Path, Lock, Uid, Request, Deadline) ->
    case socket:open(local, stream, default) of
        {ok, Socket} ->
            try
                case remaining(Deadline) of
                    0 ->
                        {error, service_timeout};
                    Wait ->
                        case socket:connect(Socket, #{family => local, path => Path}, Wait) of
                            ok -> authenticate(Socket, Lock, Uid, Request, Deadline);
                            {error, timeout} -> {error, service_timeout};
                            {error, _} -> {error, service_unavailable}
                        end
                end
            after
                socket:close(Socket)
            end;
        {error, _} ->
            {error, service_unavailable}
    end.

authenticate(Socket, Lock, Uid, Request, Deadline) ->
    case opendsc_alarm_disk_ipc:peer_credentials(Socket) of
        {ok, #{uid := Uid, pid := Pid}} ->
            case opendsc_alarm_disk_cgroup:verify(Pid, Uid, Lock) of
                ok -> send_request(Socket, Request, Deadline);
                {error, _} -> {error, service_authentication_failed}
            end;
        _ ->
            {error, service_authentication_failed}
    end.

send_request(Socket, Request, Deadline) ->
    case remaining(Deadline) of
        0 ->
            {error, service_timeout};
        Wait ->
            case socket:send(Socket, Request, Wait) of
                ok -> receive_header(Socket, Deadline);
                {error, timeout} -> {error, service_timeout};
                {error, {timeout, _}} -> {error, service_timeout};
                {error, _} -> {error, service_unavailable}
            end
    end.

receive_header(Socket, Deadline) ->
    case receive_bytes(Socket, 10, Deadline) of
        {ok, Header} ->
            case opendsc_alarm_disk_protocol:decode_header(Header) of
                {ok, {ok, 0}} -> {ok, <<>>};
                {ok, {ok, Size}} -> receive_bytes(Socket, Size, Deadline);
                {ok, {{error, Reason}, 0}} -> {error, Reason};
                {error, _} -> {error, invalid_response}
            end;
        {error, _} = Error ->
            Error
    end.

receive_bytes(Socket, Size, Deadline) ->
    case remaining(Deadline) of
        0 ->
            {error, service_timeout};
        Wait ->
            case socket:recv(Socket, Size, Wait) of
                {ok, Bytes} when byte_size(Bytes) =:= Size -> {ok, Bytes};
                {ok, _} -> {error, invalid_response};
                {error, timeout} -> {error, service_timeout};
                {error, {timeout, _}} -> {error, service_timeout};
                {error, _} -> {error, service_unavailable}
            end
    end.

remaining(Deadline) ->
    max(0, Deadline - erlang:monotonic_time(millisecond)).

-module(opendsc_audit_sync).
-moduledoc <<
    "Bounded authenticated client for the fixed F15 audit synchronization broker.\n\n",
    "The broker accepts no commands and synchronizes only `opendsc-audit`. ",
    "The audit owner must observe its exact event in the persistent namespace ",
    "before invoking this barrier; a barrier alone does not establish receipt.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The production socket is ",
    "`/run/opendsc-audit-sync.sock`, owned by root with mode 0660. ",
    "Linux SO_PEERCRED must identify a root peer. The caller supplies one ",
    "absolute monotonic millisecond deadline, at most 300000 ms away. ",
    "See ADR-0016 for deployment and permission requirements.\n"
>>.
-include_lib("kernel/include/file.hrl").
-export([sync/1]).
-ifdef(TEST).
-export([sync_test/3]).
-endif.

-define(SOCKET, "/run/opendsc-audit-sync.sock").
-define(ACK, <<"SYNCED\n">>).

-doc "Synchronize the fixed audit namespace through its root-owned broker before an absolute deadline. Returns an explicit failure, never a mailbox-drain acknowledgement. Introduced in 0.1.0. F15 addition.".
-spec sync(term()) -> ok | {error, atom()}.
sync(Deadline) ->
    case budget(Deadline) of
        {ok, _} ->
            case os:type() of
                {unix, linux} ->
                    case safe_socket() of
                        ok -> connect(?SOCKET, Deadline, 0);
                        {error, _} = Error -> Error
                    end;
                _ ->
                    {error, unsupported_platform}
            end;
        {error, _} = Error ->
            Error
    end.

-ifdef(TEST).
-doc "Exercise the native protocol with an isolated socket and expected UID in test builds only. Introduced in 0.1.0. F15 addition.".
-spec sync_test(binary(), term(), non_neg_integer()) -> ok | {error, atom()}.
sync_test(Path, Deadline, Uid) ->
    case budget(Deadline) of
        {ok, _} -> connect(Path, Deadline, Uid);
        {error, _} = Error -> Error
    end.
-endif.

safe_socket() ->
    case {file:read_link_info("/run"), file:read_link_info(?SOCKET)} of
        {
            {ok, #file_info{type = directory, uid = 0, mode = ParentMode}},
            {ok, #file_info{type = other, uid = 0, mode = Mode, links = 1}}
        } when
            ParentMode band 8#022 =:= 0,
            Mode band 8#170000 =:= 8#140000,
            Mode band 8#7777 =:= 8#660
        ->
            ok;
        _ ->
            {error, audit_failure}
    end.

connect(Path, Deadline, Uid) ->
    case socket:open(local, stream, default) of
        {ok, Socket} ->
            try
                case budget(Deadline) of
                    {ok, Wait} ->
                        case socket:connect(Socket, #{family => local, path => Path}, Wait) of
                            ok -> authenticate(Socket, Deadline, Uid);
                            {error, timeout} -> {error, audit_timeout};
                            {error, _} -> {error, audit_failure}
                        end;
                    {error, _} = Error ->
                        Error
                end
            after
                socket:close(Socket)
            end;
        {error, _} ->
            {error, audit_failure}
    end.

authenticate(Socket, Deadline, Uid) ->
    case opendsc_alarm_disk_ipc:peer_credentials(Socket) of
        {ok, #{uid := Uid}} -> receive_ack(Socket, Deadline, <<>>);
        _ -> {error, audit_failure}
    end.

receive_ack(Socket, Deadline, Received) ->
    case budget(Deadline) of
        {ok, _} when Received =:= ?ACK ->
            ok;
        {ok, _} when byte_size(Received) >= byte_size(?ACK) ->
            {error, audit_failure};
        {ok, Wait} ->
            case socket:recv(Socket, byte_size(?ACK) - byte_size(Received), Wait) of
                {ok, Bytes} when byte_size(Bytes) > 0 ->
                    receive_ack(Socket, Deadline, <<Received/binary, Bytes/binary>>);
                {error, timeout} ->
                    {error, audit_timeout};
                {error, {timeout, _}} ->
                    {error, audit_timeout};
                _ ->
                    {error, audit_failure}
            end;
        {error, _} = Error ->
            Error
    end.

budget(Deadline) when is_integer(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Wait when Wait =< 0 -> {error, audit_timeout};
        Wait when Wait =< 300000 -> {ok, Wait};
        _ -> {error, invalid_request}
    end;
budget(_) ->
    {error, invalid_request}.

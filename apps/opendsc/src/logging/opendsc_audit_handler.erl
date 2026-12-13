-module(opendsc_audit_handler).
-moduledoc """
Fixed-namespace OTP audit handler and synchronous durability adapter.

Only normalized audit reports enter the dedicated native journal. General
events remain on the existing handler. Logger callbacks do not acknowledge
privileged effects: the core owner calls `write/3`, which observes the exact
message under journald's trusted current UID/PID/service before requesting the
root-peer-checked synchronization barrier. A failed stage never returns `ok`.
Logger-path failures emit only a bounded general management failure event.

History and recovery synchronize the namespace, check persistent-store
permissions and integrity through the restricted command runner, and decode
all rows through the bounded reader. Historical PIDs are deliberately allowed;
UID and service checks remain mandatory. No alternate sink, executable,
namespace, service identity or request-owned callback is configurable.

## Configuration

This module reads no configuration. The fixed service is `opendsc.service`;
the native endpoint is `/run/systemd/journal.opendsc-audit/socket` and the
persistent directory is `/var/log/journal/<machine-id>.opendsc-audit`.
The machine ID comes from `/etc/machine-id`. OpenDSC must run as non-root with
read access to the separately retained journal and access to the fixed sync
broker. The OTP handler requires `config => #{}` and the shared JSON formatter.
Direct calls share one absolute monotonic deadline at most 300000 ms away;
the logger callback has a 5000 ms budget. Startup/lifecycle integration must
validate these prerequisites before enabling management.
Introduced in 0.1.0. F15 addition.
""".
-include_lib("kernel/include/file.hrl").
-export([
    install/0,
    restore/1,
    adding_handler/1,
    removing_handler/1,
    changing_config/3,
    log/2,
    write/3,
    recover/1,
    history/2
]).
-ifdef(TEST).
-export([write_test/4, machine_id_test/1]).
-endif.

-define(SOCKET, "/run/systemd/journal.opendsc-audit/socket").

-doc "Install the fixed OTP audit handler without replacing an existing handler; identical existing configuration is preserved. Native readiness remains the owner's responsibility. Introduced in 0.1.0.".
-spec install() -> ok | {error, atom()}.
install() ->
    case logger:get_handler_config(opendsc_audit) of
        {error, {not_found, opendsc_audit}} ->
            logger:add_handler(opendsc_audit, ?MODULE, #{
                level => info, config => #{}, formatter => {opendsc_json_formatter, #{}}
            });
        {ok, #{module := ?MODULE} = Existing} ->
            case adding_handler(Existing) of
                {ok, _} -> ok;
                {error, _} -> {error, conflicting_audit_handler}
            end;
        {ok, _} ->
            {error, conflicting_audit_handler};
        {error, _} ->
            {error, audit_failure}
    end.

-doc "Restore the pre-start logger state: remove only a newly installed native handler, preserve an unchanged preexisting handler, and explicitly reject concurrent replacement. Introduced in 0.1.0.".
-spec restore(term()) -> ok | {error, atom()}.
restore({error, {not_found, opendsc_audit}}) ->
    case logger:get_handler_config(opendsc_audit) of
        {ok, #{module := ?MODULE}} -> logger:remove_handler(opendsc_audit);
        {error, {not_found, opendsc_audit}} -> ok;
        _ -> {error, conflicting_audit_handler}
    end;
restore({ok, #{id := opendsc_audit} = Previous}) ->
    case logger:get_handler_config(opendsc_audit) of
        {ok, Previous} -> ok;
        _ -> {error, conflicting_audit_handler}
    end;
restore(_) ->
    {error, invalid_audit_handler}.

-doc "Accept only the fixed native sink with the shared JSON formatter. Does not acknowledge durability or enable management. Introduced in 0.1.0.".
-spec adding_handler(map()) -> {ok, map()} | {error, invalid_audit_handler}.
adding_handler(#{config := Config, formatter := {opendsc_json_formatter, Options}} = Handler) when
    Config =:= #{}, Options =:= #{}
->
    {ok, Handler};
adding_handler(_) ->
    {error, invalid_audit_handler}.

-doc "Release the stateless handler without affecting journal retention. Introduced in 0.1.0.".
-spec removing_handler(map()) -> ok.
removing_handler(_) -> ok.

-doc "Reject attempts to redirect the native sink or replace the shared formatter. Introduced in 0.1.0.".
-spec changing_config(set | update, map(), map()) -> {ok, map()} | {error, atom()}.
changing_config(_, _, New) -> adding_handler(New).

-doc "Forward only normalized audit reports; report transport failure through a payload-free general event, never as durable admission. Introduced in 0.1.0.".
-spec log(logger:log_event(), map()) -> ok.
log(#{msg := {report, #{event := Name, details := Fields} = Report}}, _) when
    is_map(Fields),
    (Name =:= <<"audit.intent">> orelse Name =:= <<"audit.outcome">> orelse
        Name =:= <<"audit.reconciled">>)
->
    case opendsc_log:is_normalized(Report) of
        true ->
            case write(Name, Fields, erlang:monotonic_time(millisecond) + 5000) of
                ok -> ok;
                {error, _} -> report_failure()
            end;
        false ->
            report_failure()
    end;
log(_, _) ->
    ok.

-doc "Synchronously submit, observe and synchronize one allowlisted native audit record. No asynchronous Logger acknowledgement is used. Introduced in 0.1.0.".
-spec write(term(), term(), term()) -> ok | {error, atom()}.
write(Name, Fields, Deadline) ->
    case budget(Deadline) of
        {ok, _} ->
            case opendsc_audit_codec:encode(Name, Fields, erlang:system_time(microsecond)) of
                {ok, Packet, Message} ->
                    case transport() of
                        {ok, Transport} ->
                            submit(Packet, Message, Fields, Deadline, Transport);
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

-doc "Synchronize and recover bounded retained owner metadata from the fixed persistent audit namespace without replaying effects. Introduced in 0.1.0.".
-spec recover(term()) -> {ok, [{binary(), map()}]} | {error, atom()}.
recover(Deadline) ->
    with_reader(
        fun(Query, Sender) -> opendsc_audit_reader:recover(Query, Sender, Deadline) end,
        Deadline
    ).

-doc "Synchronize and read one bounded allowlisted history page. The caller owns administrator authorization and auditing of this privileged read. Introduced in 0.1.0.".
-spec history(term(), term()) -> {ok, map()} | {error, atom()}.
history(Options, Deadline) ->
    case opendsc_audit_reader:validate_options(Options) of
        {ok, Valid} ->
            with_reader(
                fun(Query, Sender) -> opendsc_audit_reader:page(Query, Sender, Valid, Deadline) end,
                Deadline
            );
        {error, _} = Error ->
            Error
    end.

-ifdef(TEST).
-doc "Exercise write/receipt/sync ordering with isolated trusted callbacks in test builds only. Introduced in 0.1.0.".
-spec write_test(term(), term(), term(), map()) -> ok | {error, atom()}.
write_test(Name, Fields, Deadline, Transport) ->
    case opendsc_audit_codec:encode(Name, Fields, erlang:system_time(microsecond)) of
        {ok, Packet, Message} -> submit(Packet, Message, Fields, Deadline, Transport);
        {error, _} = Error -> Error
    end.

-doc "Exercise bounded machine-ID decoding without reading shared host files in test builds only. Introduced in 0.1.0.".
-spec machine_id_test(term()) -> {ok, binary()} | {error, audit_failure}.
machine_id_test(Bytes) -> parse_machine_id(Bytes).
-endif.

with_reader(Read, Deadline) ->
    case budget(Deadline) of
        {ok, _} ->
            case transport() of
                {ok, #{query := Query, sender := Sender, sync := Sync}} ->
                    case synchronize(Sync, Deadline) of
                        ok -> Read(Query, maps:remove(pid, Sender));
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

submit(Packet, Message, Fields, Deadline, #{send := Send} = Transport) ->
    case budget(Deadline) of
        {ok, _} ->
            case Send(Packet, Deadline) of
                ok -> await(Message, maps:get(event_id, Fields), Deadline, Transport);
                Error -> failure(Error)
            end;
        {error, _} = Error ->
            Error
    end.

await(
    Message,
    EventId,
    Deadline,
    #{
        query := Query, sender := #{pid := Pid} = Sender, sync := Sync
    } = Transport
) ->
    case budget(Deadline) of
        {ok, _} ->
            case Query(#{event_id => EventId, pid => Pid, limit => 2}, Deadline) of
                {ok, <<>>} ->
                    case budget(Deadline) of
                        {ok, Wait} ->
                            receive
                            after min(25, Wait) -> ok
                            end,
                            await(Message, EventId, Deadline, Transport);
                        {error, _} = Error ->
                            Error
                    end;
                {ok, Bytes} when is_binary(Bytes), byte_size(Bytes) =< 32769 ->
                    case binary:split(Bytes, <<"\n">>, [global]) of
                        [Line, <<>>] ->
                            case opendsc_audit_codec:receipt(Line, Sender, Message) of
                                {ok, #{event_id := EventId}, _} ->
                                    synchronize(Sync, Deadline);
                                _ ->
                                    {error, audit_failure}
                            end;
                        _ ->
                            {error, audit_failure}
                    end;
                Error ->
                    failure(Error)
            end;
        {error, _} = Error ->
            Error
    end.

synchronize(Sync, Deadline) ->
    case budget(Deadline) of
        {ok, _} ->
            case Sync(Deadline) of
                ok ->
                    case budget(Deadline) of
                        {ok, _} -> ok;
                        {error, _} = Error -> Error
                    end;
                Error ->
                    failure(Error)
            end;
        {error, _} = Error ->
            Error
    end.

transport() ->
    case {opendsc_alarm_disk_ipc:self_credentials(), machine_id()} of
        {{ok, #{uid := Uid, pid := Pid}}, {ok, Machine}} when Uid > 0 ->
            Directory = "/var/log/journal/" ++ binary_to_list(Machine) ++ ".opendsc-audit",
            Base = [
                "--quiet",
                "--no-pager",
                "--all",
                "--output=json",
                "--output-fields=MESSAGE,__CURSOR,_UID,_PID,_SYSTEMD_UNIT,"
                "OPENDSC_AUDIT_EVENT_ID,OPENDSC_AUDIT_OPERATION_ID",
                "--directory=" ++ Directory,
                "_UID=" ++ integer_to_list(Uid),
                "_SYSTEMD_UNIT=opendsc.service",
                "SYSLOG_IDENTIFIER=opendsc-audit"
            ],
            {ok, #{
                sender => #{uid => Uid, pid => Pid, unit => <<"opendsc.service">>},
                send => fun send/2,
                sync => fun opendsc_audit_sync:sync/1,
                query => fun(Selectors, Deadline) ->
                    opendsc_audit_command:query(selectors(Selectors, Base), Deadline)
                end
            }};
        _ ->
            {error, audit_failure}
    end.

selectors(Selectors, Base) ->
    maps:fold(
        fun
            (limit, Limit, Args) -> ["--lines=+" ++ integer_to_list(Limit) | Args];
            (cursor, Cursor, Args) -> ["--cursor=" ++ binary_to_list(Cursor) | Args];
            (after_cursor, Cursor, Args) -> ["--after-cursor=" ++ binary_to_list(Cursor) | Args];
            (event_id, Id, Args) -> ["OPENDSC_AUDIT_EVENT_ID=" ++ binary_to_list(Id) | Args];
            (pid, Pid, Args) -> ["_PID=" ++ integer_to_list(Pid) | Args]
        end,
        Base,
        Selectors
    ).

machine_id() ->
    case file:open("/etc/machine-id", [read, raw, binary]) of
        {ok, File} ->
            try
                case file:read(File, 34) of
                    {ok, Bytes} -> parse_machine_id(Bytes);
                    _ -> {error, audit_failure}
                end
            after
                file:close(File)
            end;
        _ ->
            {error, audit_failure}
    end.

parse_machine_id(<<Machine:32/binary, "\n">>) ->
    parse_machine_id(Machine);
parse_machine_id(Machine) when is_binary(Machine), byte_size(Machine) =:= 32 ->
    case
        lists:all(
            fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
            binary_to_list(Machine)
        )
    of
        true -> {ok, Machine};
        false -> {error, audit_failure}
    end;
parse_machine_id(_) ->
    {error, audit_failure}.

send(Packet, Deadline) ->
    case safe_endpoint() of
        true ->
            case socket:open(local, dgram, default) of
                {ok, Socket} ->
                    try
                        case budget(Deadline) of
                            {ok, Wait} ->
                                case
                                    socket:sendto(
                                        Socket,
                                        Packet,
                                        #{
                                            family => local, path => ?SOCKET
                                        },
                                        [],
                                        Wait
                                    )
                                of
                                    ok -> ok;
                                    Error -> failure(Error)
                                end;
                            {error, _} = Error ->
                                Error
                        end
                    after
                        socket:close(Socket)
                    end;
                _ ->
                    {error, audit_failure}
            end;
        false ->
            {error, audit_failure}
    end.

safe_endpoint() ->
    lists:all(
        fun(Path) ->
            case file:read_link_info(Path) of
                {ok, #file_info{type = directory, uid = 0, mode = Mode}} ->
                    Mode band 8#022 =:= 0;
                _ ->
                    false
            end
        end,
        ["/run", "/run/systemd", "/run/systemd/journal.opendsc-audit"]
    ) andalso
        case file:read_link_info(?SOCKET) of
            {ok, #file_info{type = other, uid = 0, mode = Mode, links = 1}} ->
                Mode band 8#170000 =:= 8#140000;
            _ ->
                false
        end.

failure({error, timeout}) -> {error, audit_timeout};
failure({error, audit_timeout}) -> {error, audit_timeout};
failure(_) -> {error, audit_failure}.

budget(Deadline) when is_integer(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Wait when Wait > 0, Wait =< 300000 -> {ok, Wait};
        Wait when Wait =< 0 -> {error, audit_timeout};
        _ -> {error, invalid_request}
    end;
budget(_) ->
    {error, invalid_request}.

report_failure() ->
    opendsc_log:emit(<<"management.request">>, #{
        actor_id => null,
        actor_role => null,
        operation => unknown_operation,
        result => failed,
        version => null,
        reason => audit_failure
    }).

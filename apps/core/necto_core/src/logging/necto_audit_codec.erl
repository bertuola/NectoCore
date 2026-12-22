-module(necto_audit_codec).
-moduledoc """
Bounded native-journal audit envelopes and allowlisted history projections.

Journal sender fields beginning with an underscore must come from journald,
not an HTTP request or the message body. Receipt checks include the current
PID; retained history may omit that check but must retain the service and UID
checks. A valid envelope is not evidence that journald synchronized it.

## Configuration

This module reads no configuration. Callers supply event fields, timestamps,
journal records and the expected service identity.

## Envelope limits

Messages are at most 16384 bytes with at most eight JSON nesting levels.
Outer journal JSON records are at most 32768 bytes. Journal cursors are opaque,
nonempty UTF-8 strings of at most 4096 bytes without ASCII control characters.
Required fields pass the shared management allowlist before encoding and
after decoding. Numeric version metadata has at most 64 bytes in Erlang's
external representation, preventing unbounded integer-to-text conversion.
These transport limits do not change F10's Erlang input contract.
Introduced in 0.1.0. F15 addition.
""".
-export([encode/3, decode/2, decode_journal/2, receipt/3]).

-define(MAX_MESSAGE, 16384).
-define(MAX_JOURNAL_RECORD, 32768).
-define(FIELDS, [actor_id, actor_role, operation, result, operation_id, event_id, version]).
-define(CONFIG_FIELDS, [target, source, sequence]).

-doc "Encode one complete audit event through the shared JSON formatter into a native journal packet and its exact message. Returns a bounded validation error. Introduced in 0.1.0.".
-spec encode(term(), term(), term()) ->
    {ok, binary(), binary()} | {error, invalid_audit_record}.
encode(Name, Fields, Time) when
    is_map(Fields), is_integer(Time), Time >= 0, Time =< 253402300799999999
->
    case valid_fields(Name, Fields) of
        true ->
            Event = necto_core_log:event(Name, Fields),
            Line = iolist_to_binary(
                necto_json_formatter:format(
                    #{level => info, msg => {report, Event}, meta => #{time => Time}}, #{}
                )
            ),
            Message = binary:part(Line, 0, byte_size(Line) - 1),
            case byte_size(Message) =< ?MAX_MESSAGE of
                true ->
                    Packet = iolist_to_binary([
                        "PRIORITY=5\nSYSLOG_IDENTIFIER=opendsc-audit\n",
                        "OPENDSC_AUDIT_EVENT_ID=",
                        maps:get(event_id, Fields),
                        "\n",
                        "OPENDSC_AUDIT_OPERATION_ID=",
                        maps:get(operation_id, Fields),
                        "\n",
                        "MESSAGE=",
                        Message,
                        "\n"
                    ]),
                    {ok, Packet, Message};
                false ->
                    {error, invalid_audit_record}
            end;
        false ->
            {error, invalid_audit_record}
    end;
encode(_, _, _) ->
    {error, invalid_audit_record}.

-doc "Validate journald's trusted service/UID and optional PID, native correlation fields, and bounded message; return only the public audit projection. Introduced in 0.1.0.".
-spec decode(term(), term()) ->
    {ok, map()} | {error, untrusted_sender | invalid_audit_record}.
decode(Record, Sender) ->
    case sender_matches(Record, Sender) of
        true -> decode_message(Record);
        false -> {error, untrusted_sender}
    end.

-doc "Decode one bounded journalctl JSON object and validate its sender, envelope and opaque cursor; return only the public projection and cursor. Introduced in 0.1.0.".
-spec decode_journal(term(), term()) ->
    {ok, map(), binary()} | {error, untrusted_sender | invalid_audit_record}.
decode_journal(Bytes, Sender) ->
    decode_journal_record(Bytes, Sender, any).

-doc "Validate a journal JSON record against a sender including its current PID and require its message to equal the submitted message byte for byte. This is observation, not synchronization or proof of persistent storage. Introduced in 0.1.0.".
-spec receipt(term(), term(), term()) ->
    {ok, map(), binary()} | {error, untrusted_sender | invalid_audit_record}.
receipt(Bytes, #{pid := Pid} = Sender, ExpectedMessage) when
    is_integer(Pid),
    Pid > 0,
    Pid =< 16#FFFFFFFF,
    is_binary(ExpectedMessage),
    byte_size(ExpectedMessage) =< ?MAX_MESSAGE
->
    decode_journal_record(Bytes, Sender, {exact, ExpectedMessage});
receipt(_, _, _) ->
    {error, invalid_audit_record}.

decode_journal_record(Bytes, Sender, Expected) ->
    case bounded_document(Bytes, ?MAX_JOURNAL_RECORD) of
        {ok, Record} ->
            case decode(Record, Sender) of
                {ok, View} ->
                    Cursor = maps:get(<<"__CURSOR">>, Record, undefined),
                    case valid_cursor(Cursor) andalso message_matches(Record, Expected) of
                        true -> {ok, View, Cursor};
                        false -> {error, invalid_audit_record}
                    end;
                {error, _} = Error ->
                    Error
            end;
        error ->
            {error, invalid_audit_record}
    end.

message_matches(_, any) ->
    true;
message_matches(Record, {exact, Expected}) ->
    maps:get(<<"MESSAGE">>, Record) =:= Expected.

valid_cursor(Cursor) when is_binary(Cursor), byte_size(Cursor) > 0, byte_size(Cursor) =< 4096 ->
    unicode:characters_to_binary(Cursor, utf8, utf8) =:= Cursor andalso
        lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, binary_to_list(Cursor));
valid_cursor(_) ->
    false.

valid_fields(Name, Fields) ->
    Required = maps:with(?FIELDS, Fields),
    Context = maps:with(?CONFIG_FIELDS, Fields),
    lists:member(Name, [<<"audit.intent">>, <<"audit.outcome">>, <<"audit.reconciled">>]) andalso
        map_size(Required) =:= length(?FIELDS) andalso
        map_size(Context) =:= length(?CONFIG_FIELDS) andalso
        maps:get(details, necto_core_log:event(Name, maps:merge(Required, Context))) =:=
            maps:merge(Required, Context) andalso
        valid_configuration_context(Context) andalso
        erlang:external_size(maps:get(version, Required)) =< 64.

valid_configuration_context(Context) ->
    case
        {
            maps:get(target, Context, undefined),
            maps:get(source, Context, undefined),
            maps:get(sequence, Context, undefined)
        }
    of
        {Target, Source, Sequence} when
            is_binary(Target),
            byte_size(Target) >= 1,
            byte_size(Target) =< 4096,
            is_binary(Source),
            byte_size(Source) >= 1,
            byte_size(Source) =< 4096,
            is_integer(Sequence),
            Sequence > 0
        ->
            lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, binary_to_list(Target)) andalso
                lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, binary_to_list(Source));
        _ ->
            false
    end.

valid_decoded_fields(Name, Fields) ->
    Required = maps:with(?FIELDS, Fields),
    lists:member(Name, [<<"audit.intent">>, <<"audit.outcome">>, <<"audit.reconciled">>]) andalso
        map_size(Required) =:= length(?FIELDS) andalso
        maps:get(details, necto_core_log:event(Name, Required)) =:= Required andalso
        erlang:external_size(maps:get(version, Required)) =< 64.

valid_decoded_configuration(Details) ->
    Target = maps:find(<<"target">>, Details),
    Source = maps:find(<<"source">>, Details),
    Sequence = maps:find(<<"sequence">>, Details),
    case {Target, Source, Sequence} of
        {error, error, error} ->
            true;
        {{ok, TargetValue}, {ok, SourceValue}, {ok, SequenceValue}} ->
            valid_configuration_context(#{
                target => TargetValue,
                source => SourceValue,
                sequence => SequenceValue
            });
        _ ->
            false
    end.

sender_matches(Record, #{uid := Uid, unit := Unit} = Sender) when
    is_map(Record),
    is_integer(Uid),
    Uid >= 0,
    Uid =< 16#FFFFFFFF,
    is_binary(Unit),
    byte_size(Unit) > 0,
    byte_size(Unit) =< 128
->
    maps:get(<<"_UID">>, Record, undefined) =:= integer_to_binary(Uid) andalso
        maps:get(<<"_SYSTEMD_UNIT">>, Record, undefined) =:= Unit andalso
        pid_matches(Record, maps:find(pid, Sender));
sender_matches(_, _) ->
    false.

pid_matches(_, error) ->
    true;
pid_matches(Record, {ok, Pid}) when is_integer(Pid), Pid > 0, Pid =< 16#FFFFFFFF ->
    maps:get(<<"_PID">>, Record, undefined) =:= integer_to_binary(Pid);
pid_matches(_, _) ->
    false.

decode_message(#{<<"MESSAGE">> := Message} = Record) ->
    case bounded_document(Message, ?MAX_MESSAGE) of
        {ok, Document} -> project(Record, Document);
        error -> {error, invalid_audit_record}
    end;
decode_message(_) ->
    {error, invalid_audit_record}.

bounded_document(Bytes, Limit) when is_binary(Bytes), byte_size(Bytes) =< Limit ->
    case unicode:characters_to_binary(Bytes, utf8, utf8) =:= Bytes andalso depth(Bytes, 0, false) of
        true -> parse_json(Bytes);
        false -> error
    end;
bounded_document(_, _) ->
    error.

project(Record, #{<<"event">> := Name, <<"details">> := Details, <<"ts">> := Time}) when
    is_map(Details)
->
    Fields = #{
        actor_id => maps:get(<<"actor_id">>, Details, undefined),
        actor_role => role(maps:get(<<"actor_role">>, Details, undefined)),
        operation => operation(maps:get(<<"operation">>, Details, undefined)),
        result => result(maps:get(<<"result">>, Details, undefined)),
        operation_id => maps:get(<<"operation_id">>, Details, undefined),
        event_id => maps:get(<<"event_id">>, Details, undefined),
        version => maps:get(<<"version">>, Details, undefined),
        target => maps:get(<<"target">>, Details, undefined),
        source => maps:get(<<"source">>, Details, undefined),
        sequence => maps:get(<<"sequence">>, Details, undefined)
    },
    case
        valid_decoded_fields(Name, Fields) andalso valid_decoded_configuration(Details) andalso
            valid_timestamp(Time) andalso
            maps:get(<<"OPENDSC_AUDIT_EVENT_ID">>, Record, undefined) =:= maps:get(event_id, Fields) andalso
            maps:get(<<"OPENDSC_AUDIT_OPERATION_ID">>, Record, undefined) =:=
                maps:get(operation_id, Fields)
    of
        true ->
            View0 = #{
                event_id => maps:get(event_id, Fields),
                operation_id => maps:get(operation_id, Fields),
                actor_id => maps:get(actor_id, Fields),
                role => maps:get(<<"actor_role">>, Details),
                operation => maps:get(<<"operation">>, Details),
                configuration_version => maps:get(version, Fields),
                timestamp => Time,
                stage => stage(Name),
                result => maps:get(<<"result">>, Details)
            },
            View =
                case
                    {
                        maps:find(<<"target">>, Details),
                        maps:find(<<"source">>, Details),
                        maps:find(<<"sequence">>, Details)
                    }
                of
                    {{ok, Target}, {ok, Source}, {ok, Sequence}} ->
                        View0#{target => Target, source => Source, sequence => Sequence};
                    _ ->
                        View0
                end,
            {ok, View};
        false ->
            {error, invalid_audit_record}
    end;
project(_, _) ->
    {error, invalid_audit_record}.

role(<<"viewer">>) -> viewer;
role(<<"operator">>) -> operator;
role(<<"administrator">>) -> administrator;
role(null) -> null;
role(_) -> invalid.

result(<<"success">>) -> success;
result(<<"failed">>) -> failed;
result(<<"denied">>) -> denied;
result(<<"uncertain">>) -> uncertain;
result(<<"pending">>) -> pending;
result(_) -> invalid.

operation(<<"unknown_operation">>) -> unknown_operation;
operation(Value) -> Value.

stage(<<"audit.intent">>) -> <<"intent">>;
stage(<<"audit.outcome">>) -> <<"outcome">>;
stage(<<"audit.reconciled">>) -> <<"reconciliation">>.

valid_timestamp(
    <<Year:4/binary, $-, Month:2/binary, $-, Day:2/binary, $T, Hour:2/binary, $:, Minute:2/binary,
        $:, Second:2/binary, $., Microseconds:6/binary, $Z>>
) ->
    Parts = [Year, Month, Day, Hour, Minute, Second, Microseconds],
    lists:all(
        fun(Part) ->
            lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Part))
        end,
        Parts
    ) andalso
        binary_to_integer(Year) >= 1970 andalso
        calendar:valid_date(
            binary_to_integer(Year), binary_to_integer(Month), binary_to_integer(Day)
        ) andalso
        binary_to_integer(Hour) =< 23 andalso
        binary_to_integer(Minute) =< 59 andalso
        binary_to_integer(Second) =< 59;
valid_timestamp(_) ->
    false.

parse_json(Bytes) ->
    Push = fun(Key, Value, Acc) ->
        case lists:keymember(Key, 1, Acc) of
            true -> erlang:error(duplicate_json_key);
            false -> [{Key, Value} | Acc]
        end
    end,
    try json:decode(Bytes, undefined, #{object_push => Push}) of
        {Document, _, Remainder} when is_map(Document) ->
            case lists:all(fun(C) -> lists:member(C, " \r\n\t") end, binary_to_list(Remainder)) of
                true -> {ok, Document};
                false -> error
            end;
        _ ->
            error
    catch
        error:duplicate_json_key -> error;
        error:unexpected_end -> error;
        error:{invalid_byte, _} -> error;
        error:{unexpected_sequence, _} -> error
    end.

depth(<<>>, _, _) ->
    true;
depth(<<$\\, _, Rest/binary>>, Level, true) ->
    depth(Rest, Level, true);
depth(<<$", Rest/binary>>, Level, Quoted) ->
    depth(Rest, Level, not Quoted);
depth(<<Byte, _/binary>>, Level, false) when (Byte =:= ${ orelse Byte =:= $[), Level >= 8 ->
    false;
depth(<<Byte, Rest/binary>>, Level, false) when Byte =:= ${; Byte =:= $[ ->
    depth(Rest, Level + 1, false);
depth(<<Byte, Rest/binary>>, Level, false) when Byte =:= $}; Byte =:= $] ->
    depth(Rest, Level - 1, false);
depth(<<_, Rest/binary>>, Level, Quoted) ->
    depth(Rest, Level, Quoted).

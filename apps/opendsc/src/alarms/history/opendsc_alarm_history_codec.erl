-module(opendsc_alarm_history_codec).
-moduledoc <<
    "Encode and validate durable alarm transition records.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([encode/2, encode_gap/2, encode_checkpoint/1, decode/1]).

-doc "Encode one validated privacy-projected transition as JSON. Introduced in F5 (unreleased).".
-spec encode(term(), term()) -> {ok, binary()} | {error, invalid_record}.
encode(
    Sequence,
    #{
        transition := Transition,
        alarm := #{
            key := {Type, {ObjectKind, ObjectId}},
            severity := Severity,
            event_type := EventType,
            probable_cause := Cause,
            specific_problem := Problem,
            details := Details,
            first_raised := First,
            last_changed := Last,
            cleared_at := Cleared
        }
    } = Record
) when
    is_integer(Sequence),
    Sequence > 0,
    Sequence =< 16#FFFFFFFFFFFFFFFF,
    is_atom(Transition),
    is_atom(Type),
    is_atom(ObjectKind),
    is_binary(ObjectId),
    is_atom(Severity),
    is_atom(EventType),
    is_atom(Cause),
    is_binary(Problem),
    is_map(Details)
->
    Reason =
        case Details of
            #{} when map_size(Details) =:= 0 -> null;
            #{reason := Value} when map_size(Details) =:= 1, is_atom(Value) ->
                atom_to_binary(Value, utf8);
            _ ->
                invalid
        end,
    BasePayload = #{
        <<"sequence">> => Sequence,
        <<"transition">> => atom_to_binary(Transition, utf8),
        <<"type">> => atom_to_binary(Type, utf8),
        <<"object_kind">> => atom_to_binary(ObjectKind, utf8),
        <<"object_id">> => ObjectId,
        <<"severity">> => atom_to_binary(Severity, utf8),
        <<"event_type">> => atom_to_binary(EventType, utf8),
        <<"probable_cause">> => atom_to_binary(Cause, utf8),
        <<"specific_problem">> => Problem,
        <<"reason">> => Reason,
        <<"first_raised">> => First,
        <<"last_changed">> => Last,
        <<"cleared_at">> =>
            case Cleared of
                undefined -> null;
                _ -> Cleared
            end
    },
    case transition_payload(BasePayload, Record) of
        {ok, Payload} ->
            case validate(Payload) of
                {ok, Sequence, Record} ->
                    {ok, iolist_to_binary(json:encode(Payload))};
                _ ->
                    {error, invalid_record}
            end;
        error ->
            {error, invalid_record}
    end;
encode(_, _) ->
    {error, invalid_record}.

transition_payload(Payload, #{transition_id := Id}) when is_binary(Id), byte_size(Id) =:= 16 ->
    {ok, Payload#{
        <<"record_version">> => 2,
        <<"transition_id">> => string:lowercase(binary:encode_hex(Id))
    }};
transition_payload(_, #{transition_id := _}) ->
    error;
transition_payload(Payload, _) ->
    {ok, Payload}.

-doc "Encode one inclusive interval of history lost during a storage outage. Introduced in F5 (unreleased).".
-spec encode_gap(term(), term()) -> {ok, binary()} | {error, invalid_record}.
encode_gap(From, Until) when
    is_integer(From), From > 0, is_integer(Until), Until >= From, Until =< 16#FFFFFFFFFFFFFFFF
->
    {ok,
        iolist_to_binary(
            json:encode(#{
                <<"gap_from">> => From,
                <<"gap_until">> => Until
            })
        )};
encode_gap(_, _) ->
    {error, invalid_record}.

-doc "Encode the last evicted sequence when compaction retains no transitions. Introduced in F5 (unreleased).".
-spec encode_checkpoint(term()) -> {ok, binary()} | {error, invalid_record}.
encode_checkpoint(Sequence) when
    is_integer(Sequence), Sequence > 0, Sequence =< 16#FFFFFFFFFFFFFFFF
->
    {ok, iolist_to_binary(json:encode(#{<<"checkpoint">> => Sequence}))};
encode_checkpoint(_) ->
    {error, invalid_record}.

-doc "Decode one JSON record using fixed allowlists without creating atoms. Introduced in F5 (unreleased).".
-spec decode(binary()) ->
    {ok, pos_integer(), map()}
    | {gap, pos_integer(), pos_integer()}
    | {checkpoint, pos_integer()}
    | {error, invalid_record}.
decode(Bytes) when is_binary(Bytes), byte_size(Bytes) =< 65536 ->
    try json:decode(Bytes) of
        Value -> validate(Value)
    catch
        error:_ -> {error, invalid_record}
    end;
decode(_) ->
    {error, invalid_record}.

validate(#{<<"checkpoint">> := Sequence} = Payload) when
    map_size(Payload) =:= 1,
    is_integer(Sequence),
    Sequence > 0,
    Sequence =< 16#FFFFFFFFFFFFFFFF
->
    {checkpoint, Sequence};
validate(#{<<"gap_from">> := From, <<"gap_until">> := Until} = Payload) when
    map_size(Payload) =:= 2,
    is_integer(From),
    From > 0,
    is_integer(Until),
    Until >= From,
    Until =< 16#FFFFFFFFFFFFFFFF
->
    {gap, From, Until};
validate(
    #{<<"record_version">> := 2, <<"transition_id">> := Encoded} = Payload
) when map_size(Payload) =:= 15, is_binary(Encoded), byte_size(Encoded) =:= 32 ->
    try binary:decode_hex(Encoded) of
        Id ->
            case string:lowercase(binary:encode_hex(Id)) =:= Encoded of
                true ->
                    case
                        validate(maps:without([<<"record_version">>, <<"transition_id">>], Payload))
                    of
                        {ok, Sequence, Record} -> {ok, Sequence, Record#{transition_id => Id}};
                        _ -> {error, invalid_record}
                    end;
                false ->
                    {error, invalid_record}
            end
    catch
        error:badarg -> {error, invalid_record}
    end;
validate(
    #{
        <<"sequence">> := Sequence,
        <<"transition">> := TransitionBin,
        <<"type">> := TypeBin,
        <<"object_kind">> := KindBin,
        <<"object_id">> := ObjectId,
        <<"severity">> := SeverityBin,
        <<"event_type">> := EventTypeBin,
        <<"probable_cause">> := CauseBin,
        <<"specific_problem">> := Problem,
        <<"reason">> := ReasonBin,
        <<"first_raised">> := First,
        <<"last_changed">> := Last,
        <<"cleared_at">> := ClearedValue
    } = Payload
) when
    map_size(Payload) =:= 13,
    is_integer(Sequence),
    Sequence > 0,
    Sequence =< 16#FFFFFFFFFFFFFFFF
->
    Transition = transition(TransitionBin),
    Type = alarm_type(TypeBin),
    Kind = object_kind(KindBin),
    Severity = severity(SeverityBin),
    Details = details(ReasonBin),
    Cleared =
        case ClearedValue of
            null -> undefined;
            _ -> ClearedValue
        end,
    Object = {Kind, ObjectId},
    case
        Transition =/= invalid andalso Type =/= invalid andalso Severity =/= invalid andalso
            Details =/= invalid andalso valid_object(Type, Object, Severity) andalso
            valid_definition(Type, EventTypeBin, CauseBin, Problem) andalso
            valid_time(First) andalso valid_time(Last) andalso
            (Cleared =:= undefined orelse valid_time(Cleared))
    of
        true ->
            {ok, Definition} = historical_definition(Type, EventTypeBin),
            Alarm = Definition#{
                key => {Type, Object},
                severity => Severity,
                details => Details,
                first_raised => First,
                last_changed => Last,
                cleared_at => Cleared
            },
            {ok, Sequence, #{transition => Transition, alarm => Alarm}};
        false ->
            {error, invalid_record}
    end;
validate(_) ->
    {error, invalid_record}.

valid_object(memory_high, {node, Name} = Object, _) ->
    is_binary(Name) andalso opendsc_alarm_query:valid_filters(#{object => Object});
valid_object(Type, {node, Name} = Object, _) when
    Type =:= configuration_persistence_failed;
    Type =:= configuration_last_known_good;
    Type =:= local_overload
->
    is_binary(Name) andalso opendsc_alarm_query:valid_filters(#{object => Object});
valid_object(Type, {_, Id} = Object, Severity) when is_binary(Id) ->
    is_list(unicode:characters_to_list(Id)) andalso
        nexgen_alarm_catalogue:valid(Type, Object, Severity);
valid_object(Type, Object, Severity) ->
    nexgen_alarm_catalogue:valid(Type, Object, Severity).

valid_definition(Type, EventType, Cause, Problem) ->
    case historical_definition(Type, EventType) of
        {ok, #{event_type := E, probable_cause := C, specific_problem := Problem}} ->
            EventType =:= atom_to_binary(E, utf8) andalso Cause =:= atom_to_binary(C, utf8);
        _ ->
            false
    end.

historical_definition(sctp_parameters_inconsistent, <<"communicationsAlarm">>) ->
    {ok, Definition} = nexgen_alarm_catalogue:lookup(sctp_parameters_inconsistent),
    {ok, Definition#{event_type => communicationsAlarm}};
historical_definition(Type, _) ->
    nexgen_alarm_catalogue:lookup(Type).

valid_time(Time) ->
    is_integer(Time) andalso Time >= 0 andalso Time =< 16#7FFFFFFFFFFFFFFF.

transition(<<"raised">>) -> raised;
transition(<<"changed">>) -> changed;
transition(<<"cleared">>) -> cleared;
transition(<<"acknowledged">>) -> acknowledged;
transition(_) -> invalid.

alarm_type(<<"peer_down">>) -> peer_down;
alarm_type(<<"peer_overloaded">>) -> peer_overloaded;
alarm_type(<<"local_overload">>) -> local_overload;
alarm_type(<<"realm_unreachable">>) -> realm_unreachable;
alarm_type(<<"capabilities_exchange_failed">>) -> capabilities_exchange_failed;
alarm_type(<<"backend_failing">>) -> backend_failing;
alarm_type(<<"duplicate_peer_connection">>) -> duplicate_peer_connection;
alarm_type(<<"sctp_path_down">>) -> sctp_path_down;
alarm_type(<<"sctp_parameters_inconsistent">>) -> sctp_parameters_inconsistent;
alarm_type(<<"configuration_persistence_failed">>) -> configuration_persistence_failed;
alarm_type(<<"configuration_last_known_good">>) -> configuration_last_known_good;
alarm_type(<<"memory_high">>) -> memory_high;
alarm_type(<<"disk_almost_full">>) -> disk_almost_full;
alarm_type(_) -> invalid.

object_kind(<<"peer">>) -> peer;
object_kind(<<"realm">>) -> realm;
object_kind(<<"backend">>) -> backend;
object_kind(<<"node">>) -> node;
object_kind(<<"disk">>) -> disk;
object_kind(_) -> invalid.

severity(<<"warning">>) -> warning;
severity(<<"minor">>) -> minor;
severity(<<"major">>) -> major;
severity(<<"critical">>) -> critical;
severity(_) -> invalid.

details(null) -> #{};
details(<<"watchdog_timeout">>) -> #{reason => watchdog_timeout};
details(<<"connection_closed">>) -> #{reason => connection_closed};
details(<<"capabilities_timeout">>) -> #{reason => capabilities_timeout};
details(<<"capabilities_rejected">>) -> #{reason => capabilities_rejected};
details(<<"no_common_application">>) -> #{reason => no_common_application};
details(<<"duplicate_connection">>) -> #{reason => duplicate_connection};
details(<<"resource_high">>) -> #{reason => resource_high};
details(<<"sctp_path_down">>) -> #{reason => sctp_path_down};
details(<<"sctp_parameters_inconsistent">>) -> #{reason => sctp_parameters_inconsistent};
details(<<"persistence_failed">>) -> #{reason => persistence_failed};
details(<<"primary_unusable">>) -> #{reason => primary_unusable};
details(_) -> invalid.

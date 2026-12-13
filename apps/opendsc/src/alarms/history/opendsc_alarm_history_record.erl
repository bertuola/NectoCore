-module(opendsc_alarm_history_record).
-moduledoc <<
    "Project live alarm transitions to privacy-safe durable records.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([project/1, replay_id/3]).

-doc "Validate and remove live-only or unregistered fields from a transition. Introduced in F5 (unreleased).".
-spec project(term()) -> {ok, map()} | {error, invalid_record}.
project(
    #{
        transition := Kind,
        alarm := #{
            key := {Type, Object},
            severity := Severity,
            event_type := EventType,
            probable_cause := Cause,
            specific_problem := Problem,
            details := Details,
            first_raised := First,
            last_changed := Last,
            cleared_at := Cleared
        } = Alarm
    } = Record
) ->
    case
        lists:member(Kind, [raised, changed, cleared, acknowledged]) andalso
            nexgen_alarm_catalogue:valid(Type, Object, Severity) andalso
            nexgen_alarm_catalogue:valid_details(Details) andalso
            valid_time(First) andalso valid_time(Last) andalso
            (Cleared =:= undefined orelse valid_time(Cleared)) andalso
            valid_definition(Type, EventType, Cause, Problem) andalso
            valid_transition_id(Record)
    of
        true ->
            Fields = [
                key,
                severity,
                event_type,
                probable_cause,
                specific_problem,
                details,
                first_raised,
                last_changed,
                cleared_at
            ],
            Durable = maps:with(Fields, Alarm),
            Base = #{transition => Kind, alarm => Durable#{key => durable_key(Type, Object)}},
            {ok, maps:merge(Base, maps:with([transition_id], Record))};
        false ->
            {error, invalid_record}
    end;
project(_) ->
    {error, invalid_record}.

-doc "Return the stored transition ID or a stable ID for a legacy record. Introduced in F5 (unreleased).".
-spec replay_id(binary(), pos_integer(), map()) -> binary().
replay_id(Incarnation, Sequence, Record) when
    is_binary(Incarnation),
    byte_size(Incarnation) =:= 16,
    is_integer(Sequence),
    Sequence > 0,
    Sequence =< 16#FFFFFFFFFFFFFFFF
->
    case Record of
        #{transition_id := Id} when is_binary(Id), byte_size(Id) =:= 16 ->
            Id;
        #{} when not is_map_key(transition_id, Record) ->
            <<Id:16/binary, _/binary>> = crypto:hash(
                sha256, <<"OpenDSC legacy alarm transition", 0, Incarnation/binary, Sequence:64>>
            ),
            Id
    end.

valid_transition_id(#{transition_id := Id}) ->
    is_binary(Id) andalso byte_size(Id) =:= 16;
valid_transition_id(_) ->
    true.

valid_time(Time) ->
    is_integer(Time) andalso Time >= 0.

durable_key(Type, {node, Node}) ->
    {Type, {node, atom_to_binary(Node, utf8)}};
durable_key(Type, Object) ->
    {Type, Object}.

valid_definition(Type, EventType, Cause, Problem) ->
    case nexgen_alarm_catalogue:lookup(Type) of
        {ok, #{
            event_type := EventType,
            probable_cause := Cause,
            specific_problem := Problem
        }} ->
            true;
        _ ->
            false
    end.

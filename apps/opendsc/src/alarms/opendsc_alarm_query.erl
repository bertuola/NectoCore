-module(opendsc_alarm_query).
-moduledoc <<
    "Validate and evaluate bounded alarm history query filters.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([valid_filters/1, matches/4]).

-doc "Validate exact-match history filters without using current peer configuration. Introduced in F5 (unreleased).".
-spec valid_filters(term()) -> boolean().
valid_filters(Filters) when is_map(Filters) ->
    maps:fold(fun(Key, Value, Valid) -> Valid andalso valid_filter(Key, Value) end, true, Filters);
valid_filters(_) ->
    false.

-doc "Match a validated transition against filters and an optional half-open UTC microsecond interval. Both bounds undefined means all retained times. Introduced in F5 (unreleased).".
-spec matches(map(), non_neg_integer() | undefined, non_neg_integer() | undefined, map()) ->
    boolean().
matches(
    #{transition := Transition, alarm := #{key := {Type, Object}, last_changed := Time} = Alarm},
    From,
    Until,
    Filters
) ->
    within_interval(Time, From, Until) andalso
        maps:fold(
            fun
                (type, Value, Match) -> Match andalso Type =:= Value;
                (object, Value, Match) -> Match andalso same_object(Object, Value);
                (transition, Value, Match) -> Match andalso Transition =:= Value;
                (Key, Value, Match) -> Match andalso maps:get(Key, Alarm, undefined) =:= Value
            end,
            true,
            Filters
        ).

within_interval(_, undefined, undefined) -> true;
within_interval(Time, From, Until) -> Time >= From andalso Time < Until.

valid_filter(type, Type) ->
    nexgen_alarm_catalogue:lookup(Type) =/= error;
valid_filter(object, {peer, Id}) ->
    bounded_binary(Id, 255);
valid_filter(object, {realm, Realm}) ->
    bounded_binary(Realm, 255);
valid_filter(object, {node, Node}) ->
    is_atom(Node) orelse
        (bounded_binary(Node, 1020) andalso is_list(unicode:characters_to_list(Node)));
valid_filter(object, {disk, Mount}) ->
    bounded_binary(Mount, 4096) andalso is_list(unicode:characters_to_list(Mount));
valid_filter(severity, Value) ->
    lists:member(Value, [warning, minor, major, critical]);
valid_filter(event_type, Value) ->
    lists:member(Value, [communicationsAlarm, environmentalAlarm]);
valid_filter(transition, Value) ->
    lists:member(Value, [raised, changed, cleared, acknowledged]);
valid_filter(_, _) ->
    false.

bounded_binary(Value, Max) ->
    is_binary(Value) andalso byte_size(Value) > 0 andalso byte_size(Value) =< Max.

same_object({node, Left}, {node, Right}) ->
    node_name(Left) =:= node_name(Right);
same_object(Left, Right) ->
    Left =:= Right.

node_name(Name) when is_atom(Name) -> atom_to_binary(Name, utf8);
node_name(Name) -> Name.

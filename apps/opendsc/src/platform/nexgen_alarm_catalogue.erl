-module(nexgen_alarm_catalogue).
-moduledoc """
Plain-data alarm catalogue compilation and registered runtime validation.
""".
-export([from_staging/1, lookup/1, lookup/2, valid/3, valid/4, valid_details/1, valid_details/2]).

-doc "Build an alarm table from a sealed owner handoff. Introduced in 0.1.0. Unreleased P1 addition.".
-spec from_staging(map()) -> map().
from_staging(#{version := 1, sealed := true, owners := Owners}) ->
    Registrations = maps:map(fun(_, #{alarms := Alarms}) -> Alarms end, Owners),
    Definitions = maps:from_list([
        {maps:get(type, Definition), Definition}
     || Owner <- [platform, diameter],
        Provider <- maps:get(Owner, Registrations),
        Definition <- Provider
    ]),
    #{version => 1, owners => Registrations, definitions => Definitions}.

-doc "Look up alarm metadata in the registered runtime table. Introduced in 0.1.0. Unreleased P1 addition.".
-spec lookup(term()) -> {ok, map()} | error.
lookup(Type) -> lookup(Type, table()).

-doc "Look up alarm metadata in a supplied table. Introduced in 0.1.0. Unreleased P1 addition.".
-spec lookup(term(), map()) -> {ok, map()} | error.
lookup(Type, #{definitions := Definitions}) ->
    case maps:find(Type, Definitions) of
        {ok, Alarm} ->
            {ok, maps:with([severity, event_type, probable_cause, specific_problem], Alarm)};
        error ->
            error
    end.

-doc "Validate an alarm against the registered runtime table. Introduced in 0.1.0. Unreleased P1 addition.".
-spec valid(term(), term(), term()) -> boolean().
valid(Type, Object, Severity) -> valid(Type, Object, Severity, table()).

-doc "Validate an alarm against a supplied table. Introduced in 0.1.0. Unreleased P1 addition.".
-spec valid(term(), term(), term(), map()) -> boolean().
valid(Type, Object, Severity, #{definitions := Definitions}) ->
    case maps:find(Type, Definitions) of
        {ok, #{object_rule := Rule}} ->
            lists:member(Severity, [critical, major, minor, warning]) andalso
                valid_object(Rule, Object);
        error ->
            false
    end.

valid_object(#{kind := node, local_node := true}, {node, Node}) ->
    Node =:= node();
valid_object(#{kind := Kind, min_bytes := Min, max_bytes := Max} = Rule, {Kind, Value}) when
    is_binary(Value)
->
    byte_size(Value) >= Min andalso byte_size(Value) =< Max andalso
        (not maps:get(utf8, Rule, false) orelse is_list(unicode:characters_to_list(Value)));
valid_object(_, _) ->
    false.

-doc "Validate details against the registered bounded reason categories. Introduced in 0.1.0. Unreleased P1 addition.".
-spec valid_details(term()) -> boolean().
valid_details(Details) ->
    valid_details(Details, table()).

-doc "Validate details against the bounded reason categories in a supplied table. Introduced in 0.1.0. Unreleased P1 addition.".
-spec valid_details(term(), map()) -> boolean().
valid_details(Details, #{definitions := Definitions}) ->
    lists:any(
        fun(#{detail_rule := Rule}) -> valid_detail_rule(Rule, Details) end,
        maps:values(Definitions)
    ).

valid_detail_rule(_, Details) when is_map(Details), map_size(Details) =:= 0 -> true;
valid_detail_rule(#{reason := Allowed}, #{reason := Reason} = Details) when
    map_size(Details) =:= 1
->
    lists:member(Reason, Allowed);
valid_detail_rule(_, _) ->
    false.

table() ->
    case opendsc_catalogue_coordinator:snapshot() of
        {ok, #{alarms := Table}} -> Table;
        {error, not_registered} -> error(catalogue_not_registered)
    end.

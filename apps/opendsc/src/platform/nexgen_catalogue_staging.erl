-module(nexgen_catalogue_staging).
-moduledoc """
Build a versioned, plain-data handoff for application catalogue contributions.

The handoff is constructed before bootstrap and does not publish runtime
tables. Sealing requires both owners and rejects duplicate alarm types.
""".

-export([new/0, submit/3, seal/1, replace/3, is_plain_data/1]).

-type owner() :: platform | diameter.
-type contribution() :: #{events := [map()], alarms := [[map()]]}.
-type staging() :: #{
    version := 1,
    sealed := boolean(),
    owners := #{owner() => contribution()}
}.

-doc "Create an empty catalogue handoff. Introduced in 0.1.0. Unreleased P1 addition.".
-spec new() -> staging().
new() ->
    #{version => 1, sealed => false, owners => #{}}.

-doc "Submit an owner's unsealed contribution as plain data. Introduced in 0.1.0. Unreleased P1 addition.".
-spec submit(staging(), owner(), contribution()) -> {ok, staging()} | {error, term()}.
submit(#{version := 1, sealed := true}, _, _) ->
    {error, sealed};
submit(#{version := 1, sealed := false, owners := Owners} = Stage, Owner, Contribution) when
    Owner =:= platform; Owner =:= diameter
->
    case {maps:is_key(Owner, Owners), valid_contribution(Contribution)} of
        {true, true} -> duplicate_submission(Owner, maps:get(Owner, Owners), Contribution);
        {true, false} -> {error, invalid_contribution};
        {false, true} -> {ok, Stage#{owners := Owners#{Owner => Contribution}}};
        {false, false} -> {error, invalid_contribution}
    end;
submit(_, _, _) ->
    {error, invalid_staging}.

duplicate_submission(Owner, Previous, Contribution) ->
    PreviousNames = event_names(Previous),
    case [Name || Name <- event_names(Contribution), lists:member(Name, PreviousNames)] of
        [Name | _] ->
            {error, {duplicate_event, Name, Owner, Owner}};
        [] ->
            #{alarms := OldAlarms} = Previous,
            #{alarms := NewAlarms} = Contribution,
            case add_alarms(lists:append(OldAlarms), Owner, #{}) of
                {ok, Seen} ->
                    case add_alarms(lists:append(NewAlarms), Owner, Seen) of
                        {ok, _} -> {error, {duplicate_owner, Owner}};
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

event_names(#{events := Providers}) ->
    [Name || #{events := Events} <- Providers, is_list(Events), #{name := Name} <- Events].

-doc "Validate owner presence and alarm uniqueness, then seal the handoff. Introduced in 0.1.0. Unreleased P1 addition.".
-spec seal(staging()) -> {ok, staging()} | {error, term()}.
seal(#{version := 1, sealed := false, owners := Owners} = Stage) ->
    case {maps:find(platform, Owners), maps:find(diameter, Owners)} of
        {error, _} ->
            {error, {missing_owner, platform}};
        {_, error} ->
            {error, {missing_owner, diameter}};
        {{ok, Platform}, {ok, Diameter}} ->
            case unique_alarms([{platform, Platform}, {diameter, Diameter}], #{}) of
                ok -> {ok, Stage#{sealed := true}};
                {error, _} = Error -> Error
            end
    end;
seal(#{version := 1, sealed := true}) ->
    {error, sealed};
seal(_) ->
    {error, invalid_staging}.

-doc "Replace one owner in a sealed handoff and validate the replacement. Introduced in 0.1.0. Unreleased P1 addition.".
-spec replace(staging(), owner(), contribution()) -> {ok, staging()} | {error, term()}.
replace(#{version := 1, sealed := true, owners := Owners} = Stage, Owner, Contribution) ->
    Unsealed = Stage#{sealed := false, owners := maps:remove(Owner, Owners)},
    case submit(Unsealed, Owner, Contribution) of
        {ok, Updated} -> seal(Updated);
        {error, _} = Error -> Error
    end;
replace(_, _, _) ->
    {error, unsealed_catalogue}.

valid_contribution(#{events := Events, alarms := Alarms} = Contribution) ->
    map_size(Contribution) =:= 2 andalso
        is_list(Events) andalso Events =/= [] andalso
        lists:all(fun is_map/1, Events) andalso
        is_list(Alarms) andalso Alarms =/= [] andalso
        lists:all(fun valid_alarm_list/1, Alarms) andalso
        is_plain_data(Contribution);
valid_contribution(_) ->
    false.

valid_alarm_list(Alarms) ->
    nexgen_catalogue_loader:validate_alarm_data(Alarms) =:= ok.

-doc "Check that a term contains no executable or process-local values. Introduced in 0.1.0. Unreleased P1 addition.".
-spec is_plain_data(term()) -> boolean().
is_plain_data(Value) when is_atom(Value); is_number(Value); is_binary(Value) ->
    true;
is_plain_data(Value) when is_list(Value) ->
    lists:all(fun is_plain_data/1, Value);
is_plain_data(Value) when is_tuple(Value) ->
    is_plain_data(tuple_to_list(Value));
is_plain_data(Value) when is_map(Value) ->
    lists:all(
        fun({Key, Item}) -> is_plain_data(Key) andalso is_plain_data(Item) end,
        maps:to_list(Value)
    );
is_plain_data(_) ->
    false.

unique_alarms([], _) ->
    ok;
unique_alarms([{Owner, #{alarms := Providers}} | Rest], Seen) ->
    case add_alarms(lists:append(Providers), Owner, Seen) of
        {ok, Next} -> unique_alarms(Rest, Next);
        {error, _} = Error -> Error
    end.

add_alarms([], _, Seen) ->
    {ok, Seen};
add_alarms([#{type := Type} | Rest], Owner, Seen) ->
    case maps:find(Type, Seen) of
        {ok, Previous} -> {error, {duplicate_alarm, Type, Previous, Owner}};
        error -> add_alarms(Rest, Owner, Seen#{Type => Owner})
    end.
